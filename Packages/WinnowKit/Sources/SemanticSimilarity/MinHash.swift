import Foundation

/// MinHash signatures over word shingles, with banded LSH for candidate retrieval so
/// documents are never compared all-pairs.
public struct MinHasher: Sendable {
    public let permutations: Int
    public let bands: Int
    private let seeds: [UInt64]

    public init(permutations: Int = 128, bands: Int = 32) {
        precondition(permutations % bands == 0)
        self.permutations = permutations
        self.bands = bands
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        seeds = (0..<permutations).map { _ in
            state = Self.splitmix(state)
            return state
        }
    }

    public var rowsPerBand: Int { permutations / bands }

    public func signature(of shingles: Set<UInt64>) -> [UInt64] {
        var mins = [UInt64](repeating: .max, count: permutations)
        for shingle in shingles {
            for i in 0..<permutations {
                let h = Self.splitmix(shingle ^ seeds[i])
                if h < mins[i] { mins[i] = h }
            }
        }
        return mins
    }

    /// One bucket key per band.
    public func bandKeys(_ signature: [UInt64]) -> [UInt64] {
        (0..<bands).map { band in
            var key = UInt64(band) &* 0x100_0000_01B3
            for row in 0..<rowsPerBand {
                key = Self.splitmix(key ^ signature[band * rowsPerBand + row])
            }
            return key
        }
    }

    /// Estimated Jaccard similarity of the underlying shingle sets.
    public static func similarity(_ a: [UInt64], _ b: [UInt64]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var same = 0
        for i in 0..<a.count where a[i] == b[i] { same += 1 }
        return Double(same) / Double(a.count)
    }

    public static func shingles(_ words: [String], size: Int = 4) -> Set<UInt64> {
        guard words.count >= size else { return words.isEmpty ? [] : [fnv1a(words.joined(separator: " "))] }
        var result = Set<UInt64>()
        result.reserveCapacity(words.count)
        for i in 0...(words.count - size) {
            result.insert(fnv1a(words[i..<(i + size)].joined(separator: " ")))
        }
        return result
    }

    static func fnv1a(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return hash
    }

    static func splitmix(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
