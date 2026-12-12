extension MKJoiningAnalyzer {
    /// Manual elongation is available only inside an existing Arabic join.
    /// Keep the test local so moving the caret never reshapes the whole draft.
    public static func canInsertTatweel(in text: String, selection: Range<String.Index>?) -> Bool {
        guard let selection, selection.isEmpty,
              selection.lowerBound >= text.startIndex, selection.lowerBound <= text.endIndex,
              let caret = selection.lowerBound.samePosition(in: text) else { return false }

        // Look through marks and previous elongations, never through join
        // controls, whitespace, or an unrelated grapheme.
        func isNeighbor(_ scalar: Unicode.Scalar) -> Bool {
            scalar.value != 0x0640 && !MKMarkClassifier.isMark(scalar)
        }
        guard let before = text.unicodeScalars[..<caret].reversed().first(where: isNeighbor),
              let after = text.unicodeScalars[caret...].first(where: isNeighbor) else { return false }
        if before.value == MKLigatureDetector.lam {
            if MKLigatureDetector.alefFamily.contains(after.value) { return false }
            // Additional alefs in Arabic Supplement and Extended-B, plus
            // wavy/high hamza forms (see MKJoiningTypeTable).
            switch after.value {
            case 0x0672, 0x0673, 0x0675, 0x0773, 0x0774, 0x0870...0x0882: return false
            default: break
            }
        }
        let letters = analyze(text: String(before) + String(after))
        return letters.count == 2 && letters[0].state.joinsNext && letters[1].state.joinsPrevious
    }
}
