import Testing
import MKTextEngine

@Suite struct MKDraftTatweelTests {
    private func allows(_ prefix: String, _ suffix: String) -> Bool {
        let text = prefix + suffix
        let caret = text.index(text.startIndex, offsetBy: prefix.count)
        return MKJoiningAnalyzer.canInsertTatweel(in: text, selection: caret..<caret)
    }

    @Test func joinsAcrossMarksAndRepeatedTatweel() {
        #expect(allows("👩🏽‍💻 ب\u{651}\u{64E}", "ت"))
        #expect(allows("بــ", "د"))
        #expect(allows("م", "ـح"))
        #expect(allows("ب", "ا"))
        #expect(allows("ل", "ؤ"))
    }

    @Test func protectsLamAlifAcrossMarks() {
        for alef in ["ا", "أ", "إ", "آ", "ٱ", "ا\u{654}", "ا\u{655}", "ا\u{653}"] {
            #expect(!allows("ل", alef))
            #expect(!allows("سل\u{651}\u{64E}", alef + "م"))
        }
    }

    @Test func rejectsBrokenJoinsAndMissingLetters() {
        for prefix in ["", "ر", "ا", "ـ", "ب ", "ب\n", "ب\u{200C}", "ب\u{200D}", "👋", "x"] {
            #expect(!allows(prefix, "ت"))
        }
        for suffix in ["", "ـ", " ت", "ء", "2", "👋"] {
            #expect(!allows("ب", suffix))
        }
    }

    @Test func requiresASingleCaretAtACharacterBoundary() {
        let text = "بَتم"
        let caret = text.index(after: text.startIndex)
        let beforeMark = text.unicodeScalars.index(after: text.startIndex)
        #expect(!MKJoiningAnalyzer.canInsertTatweel(in: text, selection: nil))
        #expect(!MKJoiningAnalyzer.canInsertTatweel(in: text, selection: caret..<text.endIndex))
        #expect(!MKJoiningAnalyzer.canInsertTatweel(in: text, selection: beforeMark..<beforeMark))
    }
}
