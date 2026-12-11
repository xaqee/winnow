import Compression
import FileAccess
import Foundation

/// Why a ZIP container was refused. Every failure is a refusal to read, never a repair.
public enum ZipError: Error, Sendable, Equatable {
    case notAnArchive
    case malformed(String)
    case unsupported(String)
    case encrypted
    case tooManyEntries
    case entryTooLarge
    case totalSizeExceeded
}

/// A small, read-only ZIP reader for document containers (Office Open XML, OpenDocument
/// and iWork). It parses the central directory and inflates stored or DEFLATE entries into
/// memory only; nothing is ever extracted to disk.
///
/// Input is untrusted. Every offset is bounds-checked, and the reader refuses ZIP64,
/// multi-disk and encrypted archives, unknown compression methods, duplicate entry names,
/// entries whose data does not lie before the central directory, inflated output that
/// disagrees with the declared size or checksum, and anything beyond `Limits`.
/// Not thread-safe; use one instance from one task at a time.
public final class ZipArchive {
    /// Hard limits against zip bombs and malformed input.
    public struct Limits: Sendable {
        /// Archives with more entries are refused outright.
        public var maxEntries: Int
        /// Largest central directory that is read into memory.
        public var maxCentralDirectorySize: Int
        /// Largest declared uncompressed size of an entry that may be read, even as a prefix.
        public var maxEntrySize: Int
        /// Total bytes inflated from one archive across all reads.
        public var maxTotalSize: Int

        public init(maxEntries: Int = 10_000, maxCentralDirectorySize: Int = 4 << 20, maxEntrySize: Int = 64 << 20,
                    maxTotalSize: Int = 128 << 20) {
            self.maxEntries = maxEntries
            self.maxCentralDirectorySize = maxCentralDirectorySize
            self.maxEntrySize = maxEntrySize
            self.maxTotalSize = maxTotalSize
        }
    }

    /// One central directory record. Sizes are as declared and verified when read.
    public struct Entry: Sendable, Hashable {
        public let name: String
        public let compressedSize: Int
        public let uncompressedSize: Int
        public let isEncrypted: Bool
        let method: UInt16
        let crc32: UInt32
        let localHeaderOffset: Int
    }

    public let entries: [Entry]
    public let limits: Limits
    /// Bytes inflated so far, counted against `Limits.maxTotalSize`.
    public private(set) var bytesInflated = 0

    private let file: ReadOnlyFile
    private let directoryOffset: Int
    private let index: [String: Int]

    static let endRecordSize = 22
    static let maxCommentSize = 0xFFFF
    static let chunkSize = 64 * 1024

    public init(path: String, limits: Limits = Limits()) throws {
        let file = try ReadOnlyFile(path: path)
        guard file.size >= Int64(Self.endRecordSize) else { throw ZipError.notAnArchive }
        guard file.size < Int64(UInt32.max) else { throw ZipError.unsupported("ZIP64") }
        let size = Int(file.size)

        let tailLength = min(size, Self.endRecordSize + Self.maxCommentSize)
        let tail = try Bytes(file.read(at: Int64(size - tailLength), count: tailLength))
        guard let endInTail = Self.endRecordOffset(in: tail) else { throw ZipError.notAnArchive }
        let end = size - tailLength + endInTail
        if end >= 20, try Bytes(file.read(at: Int64(end - 20), count: 4)).u32(0) == 0x0706_4B50 {
            throw ZipError.unsupported("ZIP64")
        }

        let disk = tail.u16(endInTail + 4), directoryDisk = tail.u16(endInTail + 6)
        let diskEntries = tail.u16(endInTail + 8), totalEntries = Int(tail.u16(endInTail + 10))
        let directorySize = Int(tail.u32(endInTail + 12)), directoryOffset = Int(tail.u32(endInTail + 16))
        guard totalEntries != 0xFFFF, directorySize != 0xFFFF_FFFF, directoryOffset != 0xFFFF_FFFF else {
            throw ZipError.unsupported("ZIP64")
        }
        guard disk == 0, directoryDisk == 0, Int(diskEntries) == totalEntries else { throw ZipError.unsupported("multi-disk archive") }
        guard totalEntries <= limits.maxEntries else { throw ZipError.tooManyEntries }
        guard directorySize <= limits.maxCentralDirectorySize else { throw ZipError.malformed("central directory too large") }
        guard directoryOffset <= end, directorySize <= end - directoryOffset else {
            throw ZipError.malformed("central directory out of range")
        }

        let directory = try Bytes(file.read(at: Int64(directoryOffset), count: directorySize))
        let entries = try Self.parseDirectory(directory, count: totalEntries, dataLimit: directoryOffset)
        var index: [String: Int] = [:]
        for (position, entry) in entries.enumerated() {
            guard index.updateValue(position, forKey: entry.name) == nil else { throw ZipError.malformed("duplicate entry name") }
        }
        self.file = file
        self.limits = limits
        self.entries = entries
        self.directoryOffset = directoryOffset
        self.index = index
    }

    public func entry(named name: String) -> Entry? {
        index[name].map { entries[$0] }
    }

    /// The entry's bytes, or only the first `prefix` bytes when given. Large parts can be
    /// read as a prefix without inflating the rest; the checksum is verified when the whole
    /// entry is read.
    public func contents(of entry: Entry, prefix: Int? = nil) throws -> Data {
        guard !entry.isEncrypted else { throw ZipError.encrypted }
        guard entry.uncompressedSize <= limits.maxEntrySize else { throw ZipError.entryTooLarge }
        let wanted = min(entry.uncompressedSize, max(0, prefix ?? Int.max))
        guard wanted <= limits.maxTotalSize - bytesInflated else { throw ZipError.totalSizeExceeded }

        let header = try Bytes(file.read(at: Int64(entry.localHeaderOffset), count: 30))
        guard header.u32(0) == 0x0403_4B50 else { throw ZipError.malformed("local header") }
        guard header.u16(6) & 0x41 == 0 else { throw ZipError.encrypted }
        guard header.u16(8) == entry.method else { throw ZipError.malformed("local header disagrees with directory") }
        let dataStart = entry.localHeaderOffset + 30 + Int(header.u16(26)) + Int(header.u16(28))
        guard dataStart <= directoryOffset, entry.compressedSize <= directoryOffset - dataStart else {
            throw ZipError.malformed("entry data out of range")
        }

        let data: Data
        switch entry.method {
        case 0:
            guard entry.compressedSize == entry.uncompressedSize else { throw ZipError.malformed("stored size mismatch") }
            data = try file.read(at: Int64(dataStart), count: wanted)
        case 8:
            data = try inflate(at: dataStart, compressedSize: entry.compressedSize, declaredSize: entry.uncompressedSize, limit: wanted)
        default:
            throw ZipError.unsupported("compression method \(entry.method)")
        }
        bytesInflated += data.count
        if data.count == entry.uncompressedSize, Self.crc32(data) != entry.crc32 { throw ZipError.malformed("checksum mismatch") }
        return data
    }

    /// Streams raw DEFLATE through the Compression framework, stopping at `limit` bytes and
    /// refusing output that grows past the declared size.
    func inflate(at start: Int, compressedSize: Int, declaredSize: Int, limit: Int) throws -> Data {
        guard limit > 0 else { return Data() }
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw ZipError.malformed("deflate stream")
        }
        defer { compression_stream_destroy(stream) }
        let input = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.chunkSize)
        let output = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.chunkSize)
        defer {
            input.deallocate()
            output.deallocate()
        }
        stream.pointee.src_ptr = UnsafePointer(input)
        stream.pointee.src_size = 0
        stream.pointee.dst_ptr = output
        stream.pointee.dst_size = Self.chunkSize

        var result = Data()
        result.reserveCapacity(min(limit, 1 << 20))
        var consumed = 0
        while result.count < limit {
            if stream.pointee.src_size == 0, consumed < compressedSize {
                let count = min(Self.chunkSize, compressedSize - consumed)
                try file.read(at: Int64(start + consumed), into: input, count: count)
                stream.pointee.src_ptr = UnsafePointer(input)
                stream.pointee.src_size = count
                consumed += count
            }
            let pending = stream.pointee.src_size
            let flags = consumed == compressedSize ? Int32(bitPattern: COMPRESSION_STREAM_FINALIZE.rawValue) : 0
            let status = compression_stream_process(stream, flags)
            let produced = Self.chunkSize - stream.pointee.dst_size
            if produced > 0 {
                result.append(output, count: produced)
                stream.pointee.dst_ptr = output
                stream.pointee.dst_size = Self.chunkSize
            }
            guard result.count <= declaredSize else { throw ZipError.malformed("entry is larger than declared") }
            switch status {
            case COMPRESSION_STATUS_END:
                guard result.count == declaredSize else { throw ZipError.malformed("entry size mismatch") }
                return result.prefix(limit)
            case COMPRESSION_STATUS_OK:
                guard produced > 0 || stream.pointee.src_size < pending else { throw ZipError.malformed("truncated entry") }
            default:
                throw ZipError.malformed("deflate data")
            }
        }
        return result.prefix(limit)
    }

    /// The last end-of-central-directory signature whose comment fits inside the file.
    static func endRecordOffset(in tail: Bytes) -> Int? {
        var offset = tail.count - endRecordSize
        while offset >= 0 {
            if tail.u32(offset) == 0x0605_4B50, offset + endRecordSize + Int(tail.u16(offset + 20)) <= tail.count {
                return offset
            }
            offset -= 1
        }
        return nil
    }

    static func parseDirectory(_ directory: Bytes, count: Int, dataLimit: Int) throws -> [Entry] {
        var entries: [Entry] = []
        entries.reserveCapacity(count)
        var offset = 0
        for _ in 0..<count {
            guard offset <= directory.count - 46, directory.u32(offset) == 0x0201_4B50 else {
                throw ZipError.malformed("central directory record")
            }
            let flags = directory.u16(offset + 8)
            let method = directory.u16(offset + 10)
            let compressed = directory.u32(offset + 20), uncompressed = directory.u32(offset + 24)
            let nameLength = Int(directory.u16(offset + 28))
            let variable = nameLength + Int(directory.u16(offset + 30)) + Int(directory.u16(offset + 32))
            let headerOffset = directory.u32(offset + 42)
            guard compressed != 0xFFFF_FFFF, uncompressed != 0xFFFF_FFFF, headerOffset != 0xFFFF_FFFF else {
                throw ZipError.unsupported("ZIP64")
            }
            guard directory.u16(offset + 34) == 0 else { throw ZipError.unsupported("multi-disk archive") }
            guard variable <= directory.count - offset - 46 else { throw ZipError.malformed("central directory record") }
            guard Int(headerOffset) <= dataLimit - 30 else { throw ZipError.malformed("local header out of range") }
            let name = String(decoding: directory.slice(offset + 46, nameLength), as: UTF8.self)
            entries.append(Entry(name: name, compressedSize: Int(compressed), uncompressedSize: Int(uncompressed),
                                 isEncrypted: flags & 0x41 != 0 || method == 99, method: method, crc32: directory.u32(offset + 16),
                                 localHeaderOffset: Int(headerOffset)))
            offset += 46 + variable
        }
        return entries
    }

    static let crcTable: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 { crc = crc & 1 != 0 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
        return crc
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        crcTable.withUnsafeBufferPointer { table in
            data.withUnsafeBytes { bytes in
                for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
            }
        }
        return ~crc
    }
}

/// Bounds-checked little-endian reads. Out-of-range reads return zero, which every caller
/// treats as a failed signature or size check.
struct Bytes {
    let storage: [UInt8]

    init(_ data: Data) { storage = [UInt8](data) }

    var count: Int { storage.count }

    func u16(_ offset: Int) -> UInt16 {
        guard offset >= 0, offset <= storage.count - 2 else { return 0 }
        return UInt16(storage[offset]) | UInt16(storage[offset + 1]) << 8
    }

    func u32(_ offset: Int) -> UInt32 {
        guard offset >= 0, offset <= storage.count - 4 else { return 0 }
        return UInt32(storage[offset]) | UInt32(storage[offset + 1]) << 8 | UInt32(storage[offset + 2]) << 16
            | UInt32(storage[offset + 3]) << 24
    }

    func slice(_ offset: Int, _ length: Int) -> ArraySlice<UInt8> {
        guard offset >= 0, length >= 0, offset <= storage.count - length else { return [] }
        return storage[offset..<(offset + length)]
    }
}
