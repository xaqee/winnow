import Darwin
import Domain
import Foundation

public enum ExtendedAttributes {
    public static let screenCapture = "com.apple.metadata:kMDItemIsScreenCapture"
    public static let userTags = "com.apple.metadata:_kMDItemUserTags"
    public static let resourceFork = "com.apple.ResourceFork"

    public static func names(_ path: String) -> [String] {
        let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return [] }
        var buffer = [CChar](repeating: 0, count: size)
        let read = listxattr(path, &buffer, size, XATTR_NOFOLLOW)
        guard read > 0 else { return [] }
        return buffer[0..<read].split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
    }

    public static func has(_ name: String, path: String) -> Bool {
        getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    public static func value(_ name: String, path: String, limit: Int = 64 * 1024) -> Data? {
        let size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard size >= 0, size <= limit else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        return read >= 0 ? data : nil
    }

    /// Finder tags and resource fork: the metadata a user would lose by keeping the wrong copy.
    public static func userVisibleMetadata(_ path: String) -> [String: Data] {
        var result: [String: Data] = [:]
        for name in [userTags, resourceFork] {
            if let data = value(name, path: path, limit: 16 * 1024 * 1024) { result[name] = data }
        }
        return result
    }
}

public enum VolumeReader {
    public static func info(forPath path: String) -> VolumeInfo? {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [
            .volumeURLKey, .volumeLocalizedNameKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
            .volumeIsRemovableKey, .volumeIsInternalKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
        let available = values.volumeAvailableCapacityForImportantUsage.map { Int64($0) }
            ?? values.volumeAvailableCapacity.map { Int64($0) } ?? 0
        var name = values.volumeLocalizedName ?? "Disk"
        if name.hasSuffix(" - Data") { name = String(name.dropLast(7)) }
        return VolumeInfo(
            name: name,
            mountPath: values.volume?.path ?? "/",
            totalCapacity: Int64(values.volumeTotalCapacity ?? 0),
            availableCapacity: available,
            isRemovable: values.volumeIsRemovable ?? false,
            isInternal: values.volumeIsInternal ?? true
        )
    }

    public static func bootVolume() -> VolumeInfo {
        info(forPath: "/") ?? VolumeInfo(name: "Macintosh HD", mountPath: "/", totalCapacity: 0, availableCapacity: 0, isRemovable: false, isInternal: true)
    }

    /// Whether a folder is synced by iCloud Drive or another file provider.
    public static func isCloudSynced(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey])
        return values?.isUbiquitousItem ?? false
    }

    /// Space macOS reports it can free by itself (snapshots, iCloud copies, caches): the gap between
    /// capacity "for important usage" and plain available capacity. An estimate from the OS.
    public static func purgeableBytes(forPath path: String) -> Int64? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: keys),
              let important = values.volumeAvailableCapacityForImportantUsage, let plain = values.volumeAvailableCapacity else { return nil }
        return max(0, important - Int64(plain))
    }

    public static func isNetworkVolume(_ path: String) -> Bool {
        var fs = statfs()
        guard statfs(path, &fs) == 0 else { return false }
        return fs.f_flags & UInt32(MNT_LOCAL) == 0
    }
}
