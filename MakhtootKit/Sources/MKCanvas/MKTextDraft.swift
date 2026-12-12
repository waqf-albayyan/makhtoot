import Foundation

/// Explicit transforms of the insertion sheet's uncommitted string.
public enum MKTextDraft {
    public enum Digits: UInt32, Sendable {
        case western = 0x0030
        case arabicIndic = 0x0660
        case persian = 0x06F0
    }

    public static func convertDigits(in text: String, to digits: Digits) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for character in text {
            // A keycap emoji contains a Western digit. Preserve the entire
            // emoji, including the optional variation selector.
            let scalars = character.unicodeScalars
            if scalars.contains(where: { $0.value == 0x20E3 || $0.value == 0xFE0F }) {
                result.append(character)
                continue
            }
            for scalar in scalars {
                let value: UInt32
                switch scalar.value {
                case 0x0030...0x0039: value = scalar.value - Digits.western.rawValue
                case 0x0660...0x0669: value = scalar.value - Digits.arabicIndic.rawValue
                case 0x06F0...0x06F9: value = scalar.value - Digits.persian.rawValue
                default:
                    result.unicodeScalars.append(scalar)
                    continue
                }
                result.unicodeScalars.append(Unicode.Scalar(digits.rawValue + value) ?? scalar)
            }
        }
        return result
    }

    /// UTF-8 is self-synchronizing. A valid needle can only match at
    /// scalar boundaries, including individual marks inside a grapheme.
    public struct LiteralSearch: Sendable {
        private let source: Data
        private let needle: Data
        public let count: Int

        public init(in text: String, for query: String) {
            let source = Data(text.utf8)
            let needle = Data(query.utf8)
            self.source = source
            self.needle = needle
            var count = 0
            Self.forEachMatch(in: source, needle: needle) { _ in count += 1 }
            self.count = count
        }

        /// Cap generated drafts at 1 MiB before allocating the result.
        /// Direct typing and pasting have no new restriction.
        public func canReplaceAll(with replacement: String) -> Bool {
            guard count > 0 else { return false }
            let unchangedBytes = source.count - count * needle.count
            let budget = 1_048_576 - unchangedBytes
            return budget >= 0 && replacement.utf8.count <= budget / count
        }

        public func replacingAll(with replacement: String) -> String? {
            guard canReplaceAll(with: replacement) else { return nil }
            let replacementBytes = Data(replacement.utf8)
            var result = Data()
            var start = source.startIndex
            Self.forEachMatch(in: source, needle: needle) { match in
                result.append(source[start..<match.lowerBound])
                result.append(replacementBytes)
                start = match.upperBound
            }
            result.append(source[start...])
            return String(decoding: result, as: UTF8.self)
        }

        private static func forEachMatch(in source: Data, needle: Data, visit: (Range<Int>) -> Void) {
            guard !needle.isEmpty else { return }
            var start = source.startIndex
            while let match = source.range(of: needle, in: start..<source.endIndex) {
                visit(match)
                start = match.upperBound
            }
        }
    }
}
