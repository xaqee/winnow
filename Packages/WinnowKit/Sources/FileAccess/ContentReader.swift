import CryptoKit
import Darwin
import Domain
import Foundation

/// Streaming, bounded content reads. Never maps or loads whole files, never follows
/// symlinks, and refuses provider placeholders that would download on read.
public enum ContentReader {
    public static let chunkSize = 1 << 20
    public static let sampleSize = 16 * 1024
    public static let digestAlgorithm = "sha256-v1"

    /// Opens a regular file read-only and checks it still matches `expected`.
    static func openVerified(_ path: String, expected: FileSnapshot?) throws -> Int32 {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw FileAccessError(errno: errno) }
        var st = stat()
        guard fstat(fd, &st) == 0 else {
            close(fd)
            throw FileAccessError(errno: errno)
        }
        let current = FileStat.snapshot(from: st)
        guard current.kind == .file else {
            close(fd)
            throw FileAccessError.notRegularFile
        }
        if current.isDataless {
            close(fd)
            throw FileAccessError.permissionDenied
        }
        if let expected, !expected.stillDescribes(current) {
            close(fd)
            throw FileAccessError.changed
        }
        _ = fcntl(fd, F_NOCACHE, 1)
        return fd
    }

    /// Hash of three small windows (start, middle, end), or the whole file when small.
    /// A cheap filter only; never proof of equality.
    public static func sampleDigest(path: String, expected: FileSnapshot) throws -> String {
        let fd = try openVerified(path, expected: expected)
        defer { close(fd) }
        let size = expected.logicalSize
        let window = Int64(sampleSize)
        var ranges: [(offset: Int64, length: Int)] = []
        if size <= window * 3 {
            ranges.append((offset: 0, length: Int(size)))
        } else {
            let middle: Int64 = size / 2 - window / 2
            ranges.append((offset: 0, length: sampleSize))
            ranges.append((offset: middle, length: sampleSize))
            ranges.append((offset: size - window, length: sampleSize))
        }
        let capacity = max(1, ranges.map(\.length).max() ?? 1)
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 16)
        defer { buffer.deallocate() }
        var hasher = SHA256()
        for range in ranges {
            var done = 0
            while done < range.length {
                let n = pread(fd, buffer + done, range.length - done, off_t(range.offset) + off_t(done))
                if n < 0 { throw FileAccessError(errno: errno) }
                if n == 0 { break }
                done += n
            }
            guard done == range.length else { throw FileAccessError.changed }
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: done))
        }
        return hex(hasher.finalize())
    }

    /// Full streaming SHA-256. Throws `.changed` if the file changes while being read.
    public static func fullDigest(path: String, expected: FileSnapshot, cancel: CancellationFlag, onBytes: (Int) -> Void = { _ in }) throws -> String {
        let fd = try openVerified(path, expected: expected)
        defer { close(fd) }
        var hasher = SHA256()
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 16)
        defer { buffer.deallocate() }
        var total: Int64 = 0
        while true {
            if cancel.isCancelled { throw FileAccessError.cancelled }
            let n = read(fd, buffer, chunkSize)
            if n < 0 { throw FileAccessError(errno: errno) }
            if n == 0 { break }
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: n))
            total += Int64(n)
            onBytes(n)
        }
        guard total == expected.logicalSize else { throw FileAccessError.changed }
        if case let .success(after) = FileStat.snapshot(atPath: path), !expected.stillDescribes(after) {
            throw FileAccessError.changed
        }
        return hex(hasher.finalize())
    }

    /// Complete byte-for-byte comparison of two regular files.
    public static func contentsEqual(_ a: String, _ b: String, expectedA: FileSnapshot? = nil, expectedB: FileSnapshot? = nil,
                                     cancel: CancellationFlag) throws -> Bool {
        let fa = try openVerified(a, expected: expectedA)
        defer { close(fa) }
        let fb = try openVerified(b, expected: expectedB)
        defer { close(fb) }
        var sa = stat(), sb = stat()
        fstat(fa, &sa)
        fstat(fb, &sb)
        guard sa.st_size == sb.st_size else { return false }
        let bufA = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 16)
        let bufB = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 16)
        defer {
            bufA.deallocate()
            bufB.deallocate()
        }
        while true {
            if cancel.isCancelled { throw FileAccessError.cancelled }
            let na = readFully(fa, bufA, chunkSize)
            let nb = readFully(fb, bufB, chunkSize)
            if na < 0 || nb < 0 { throw FileAccessError(errno: errno) }
            if na != nb { return false }
            if na == 0 { return true }
            if memcmp(bufA, bufB, na) != 0 { return false }
        }
    }

    /// Reads up to `limit` bytes from the start of a file (for text sniffing).
    public static func prefix(path: String, limit: Int) throws -> Data {
        let fd = try openVerified(path, expected: nil)
        defer { close(fd) }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: limit, alignment: 16)
        defer { buffer.deallocate() }
        let n = readFully(fd, buffer, limit)
        if n < 0 { throw FileAccessError(errno: errno) }
        return Data(bytes: buffer, count: n)
    }

    private static func readFully(_ fd: Int32, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
        var done = 0
        while done < count {
            let n = read(fd, buffer + done, count - done)
            if n < 0 { return -1 }
            if n == 0 { break }
            done += n
        }
        return done
    }

    static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// Read-only random access to one regular file, for container formats whose index sits at
/// the end (ZIP). Opened like every other content read: no symlinks, no cloud placeholders.
/// Not thread-safe; use one instance from one task at a time.
public final class ReadOnlyFile {
    public let size: Int64
    private let fd: Int32

    public init(path: String) throws {
        let descriptor = try ContentReader.openVerified(path, expected: nil)
        var st = stat()
        guard fstat(descriptor, &st) == 0 else {
            let code = errno
            close(descriptor)
            throw FileAccessError(errno: code)
        }
        fd = descriptor
        size = Int64(st.st_size)
    }

    deinit { close(fd) }

    /// Reads exactly `count` bytes at `offset`. Throws when the range lies outside the file
    /// or the file is shorter than when it was opened.
    public func read(at offset: Int64, count: Int) throws -> Data {
        guard count > 0 else {
            try checkRange(offset, count)
            return Data()
        }
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { try read(at: offset, into: $0.baseAddress!, count: count) }
        return data
    }

    /// Reads exactly `count` bytes at `offset` into caller-owned memory.
    public func read(at offset: Int64, into buffer: UnsafeMutableRawPointer, count: Int) throws {
        try checkRange(offset, count)
        var done = 0
        while done < count {
            let n = pread(fd, buffer + done, count - done, off_t(offset) + off_t(done))
            if n < 0 {
                if errno == EINTR { continue }
                throw FileAccessError(errno: errno)
            }
            if n == 0 { throw FileAccessError.changed }
            done += n
        }
    }

    private func checkRange(_ offset: Int64, _ count: Int) throws {
        guard offset >= 0, count >= 0, offset <= size, Int64(count) <= size - offset else { throw FileAccessError.outsideScope }
    }
}
