import Testing
import MKCanvas

@Suite struct MKTextDraftTests {
    @Test func convertsOnlyTheThreeDigitFamilies() {
        let prefix = "👩🏽‍💻 1️⃣ 2\u{20E3} Aب\u{651}\u{64E} ९ Ⅷ\n"
        let text = prefix + "0١۲3٤۵6٧۸9"
        for (family, expected) in [(MKTextDraft.Digits.western, "0123456789"),
                                   (.arabicIndic, "٠١٢٣٤٥٦٧٨٩"), (.persian, "۰۱۲۳۴۵۶۷۸۹")] {
            let converted = MKTextDraft.convertDigits(in: text, to: family)
            #expect(converted.utf8.elementsEqual((prefix + expected).utf8))
            #expect(MKTextDraft.convertDigits(in: converted, to: family).utf8.elementsEqual(converted.utf8))
        }
    }

    @Test func findsIndividualMarksAndPreservesUntouchedBytes() throws {
        let text = "👩🏽‍💻 ب\u{651}\u{64E}\nب\u{64E}\u{651} e\u{301}"
        let matches = MKTextDraft.LiteralSearch(in: text, for: "\u{64E}")
        #expect(matches.count == 2)
        let deleted = try #require(matches.replacingAll(with: ""))
        #expect(deleted.utf8.elementsEqual("👩🏽‍💻 ب\u{651}\nب\u{651} e\u{301}".utf8))
        let changed = try #require(matches.replacingAll(with: "\u{650}"))
        #expect(changed.utf8.elementsEqual("👩🏽‍💻 ب\u{651}\u{650}\nب\u{650}\u{651} e\u{301}".utf8))
    }

    @Test func distinguishesCanonicallyEquivalentSequences() throws {
        let matches = MKTextDraft.LiteralSearch(in: "أ ا\u{654} أ", for: "أ")
        #expect(matches.count == 2)
        let changed = try #require(matches.replacingAll(with: "ا\u{654}"))
        #expect(changed.utf8.elementsEqual("ا\u{654} ا\u{654} ا\u{654}".utf8))
    }

    @Test func matchesAreLiteralNonoverlappingAndSinglePass() {
        let matches = MKTextDraft.LiteralSearch(in: "aaaaa.*", for: "aa")
        #expect(matches.count == 2)
        #expect(matches.replacingAll(with: "aaa") == "aaaaaaa.*")
        #expect(MKTextDraft.LiteralSearch(in: "aa.*", for: ".*").replacingAll(with: "$1") == "aa$1")
    }

    @Test func emptyOrAbsentNeedleCannotChangeText() {
        for needle in ["", "ت"] {
            let matches = MKTextDraft.LiteralSearch(in: "ب", for: needle)
            #expect(matches.count == 0)
            #expect(matches.replacingAll(with: "x") == nil)
        }
    }

    @Test func rejectsExcessiveExpansionBeforeAllocatingResult() {
        let matches = MKTextDraft.LiteralSearch(in: String(repeating: "ب", count: 2048), for: "ب")
        let replacement = String(repeating: "🌿", count: 1024)
        #expect(matches.count == 2048)
        #expect(!matches.canReplaceAll(with: replacement))
        #expect(matches.replacingAll(with: replacement) == nil)
    }
}
