import XCTest
@testable import ITonosCore

final class EngineTests: XCTestCase {
    static let engine = try! Engine()
    var engine: Engine { Self.engine }

    private func fix(_ word: String, _ options: EngineOptions = EngineOptions()) -> String? {
        if case .correction(let c) = engine.check(word, options: options) { return c.replacement }
        return nil
    }

    private func kind(_ word: String) -> Correction.Kind? {
        if case .correction(let c) = engine.check(word) { return c.kind }
        return nil
    }

    func testLexiconLoads() {
        XCTAssertGreaterThan(engine.lexicon.count, 800_000)
        XCTAssertTrue(engine.lexicon.contains("καλημέρα"))
        XCTAssertFalse(engine.lexicon.contains("καλημερα"))
    }

    func testCorrectWordsAreLeftAlone() {
        for w in ["καλημέρα", "και", "που", "πού", "πως", "πώς", "πιο", "για", "είμαι", "Ελλάδα", "αλλά", "άλλα",
                  "προϊόν", "βοήθησέ", "ΚΑΛΗΜΕΡΑ", "τι", "η", "ή"] {
            let v = engine.check(w)
            XCTAssertTrue(v == .correct || v == .ignored, "\(w): \(v)")
        }
    }

    func testMissingAccent() {
        XCTAssertEqual(fix("καλημερα"), "καλημέρα")
        XCTAssertEqual(kind("καλημερα"), .missingAccent)
        XCTAssertEqual(fix("σημερα"), "σήμερα")
        XCTAssertEqual(fix("ειμαι"), "είμαι")
        XCTAssertEqual(fix("ευχαριστω"), "ευχαριστώ")
        XCTAssertEqual(fix("αυριο"), "αύριο")
        XCTAssertEqual(fix("καλει"), "καλεί")
    }

    func testDialytika() {
        XCTAssertEqual(fix("προιον"), "προϊόν")
    }

    func testFinalSigmaAndCase() {
        XCTAssertEqual(fix("φιλοσ"), "φίλος")
        XCTAssertEqual(fix("Καλημερα"), "Καλημέρα")
        XCTAssertEqual(fix("Αθηνα"), "Αθήνα")
    }

    func testWrongAccent() {
        XCTAssertEqual(fix("ποιό"), "ποιο")
        XCTAssertEqual(fix("γιά"), "για")
        XCTAssertEqual(kind("γιά"), .wrongAccent)
    }

    func testAmbiguousAccentPicksMostCommon() {
        XCTAssertEqual(fix("αλλα"), "αλλά")
        var o = EngineOptions()
        o.pickMostCommonWhenAmbiguous = false
        if case .misspelled(let s) = engine.check("ποτε", options: o) {
            XCTAssertTrue(s.contains("ποτέ") && s.contains("πότε"))
        } else {
            XCTFail("ποτε should only be suggested when ambiguity resolution is off")
        }
    }

    func testSoundAlikeLetters() {
        XCTAssertEqual(fix("σιμερα"), "σήμερα")        // ι / η
        XCTAssertEqual(fix("παρακαλο"), "παρακαλώ")    // ο / ω
        XCTAssertEqual(fix("θελο"), "θέλω")
        XCTAssertEqual(fix("σκεφτομε"), "σκέφτομαι")   // ε / αι
        XCTAssertEqual(fix("δουλια"), "δουλειά")       // ι / ει
        XCTAssertEqual(fix("μαθιτης"), "μαθητής")
        XCTAssertEqual(fix("κοριτσει"), "κορίτσι")
        XCTAssertEqual(fix("ηχα"), "είχα")
        XCTAssertEqual(fix("ορεα"), "ωραία")
        XCTAssertEqual(fix("Ελαδα"), "Ελλάδα")         // double consonant
        XCTAssertEqual(kind("σιμερα"), .soundAlike)
    }

    func testTonosHasPriorityOverSoundAlikes() {
        // Same letters + tonos is a real word, so letters are never swapped.
        XCTAssertEqual(fix("διορθωσης"), "διόρθωσης")
        XCTAssertEqual(kind("διορθωσης"), .missingAccent)
        XCTAssertEqual(fix("κανο"), "κανό")
        XCTAssertEqual(fix("καλει"), "καλεί")
        // ...but the sound-alikes are still offered as alternatives (⌃⌥A).
        guard case .correction(let c) = engine.check("διορθωσης") else { return XCTFail() }
        XCTAssertTrue(c.alternatives.contains("διορθώσεις"), "\(c.alternatives)")
        guard case .correction(let k) = engine.check("κανο") else { return XCTFail() }
        XCTAssertTrue(k.alternatives.contains("κάνω"), "\(k.alternatives)")
    }

    func testSoundAlikeCanBeDisabled() {
        var o = EngineOptions()
        o.fixSoundAlikes = false
        guard case .misspelled(let s) = engine.check("σιμερα", options: o) else { return XCTFail() }
        XCTAssertEqual(s.first, "σήμερα")
    }

    func testTypoSuggestions() {
        XCTAssertTrue(engine.suggestions(for: "καλημεαρ").contains("καλημέρα"))
        guard case .misspelled(let s) = engine.check("ευχαρστώ") else { return XCTFail() }
        XCTAssertTrue(s.prefix(3).contains("ευχαριστώ"), "\(s)")
    }

    func testIgnoresNonGreek() {
        XCTAssertEqual(engine.check("hello"), .ignored)
        XCTAssertEqual(engine.check("α"), .ignored)
        XCTAssertEqual(engine.check("καλη123"), .ignored)
    }

    func testUserDictionary() {
        let w = "ιτονοσλεξη"
        XCTAssertNotEqual(engine.check(w), .correct)
        engine.lexicon.addUserWord(w)
        XCTAssertEqual(engine.check(w), .correct)
        engine.lexicon.removeUserWord(w)
        XCTAssertNotEqual(engine.check(w), .correct)
    }

    func testCorrectText() {
        let (text, changes) = engine.correct("Καλημερα! Τι κανεις σιμερα; Hello world, ΓΕΙΑ ΣΟΥ.")
        XCTAssertEqual(text, "Καλημέρα! Τι κάνεις σήμερα; Hello world, ΓΕΙΑ ΣΟΥ.")
        XCTAssertEqual(changes.count, 3)
    }

    func testIssueRangesAreUTF16() {
        let text = "😀 καλημερα"
        let issues = engine.issues(in: text)
        XCTAssertEqual(issues.count, 1)
        XCTAssertEqual((text as NSString).substring(with: NSRange(location: issues[0].location, length: issues[0].length)), "καλημερα")
    }
}

final class GreekTests: XCTestCase {
    func testKeyAndPhonetics() {
        XCTAssertEqual(Greek.decode(Greek.key(Greek.encode("Καλημέρας")!)), "καλημερασ")
        XCTAssertEqual(Greek.decode(Phonetics.key(Greek.key(Greek.encode("ευχαριστώ")!))), "ευχαριστο")
        XCTAssertEqual(Greek.decode(Phonetics.key(Greek.key(Greek.encode("είναι")!))), "ινε")
        XCTAssertEqual(Greek.decode(Phonetics.key(Greek.key(Greek.encode("ούτε")!))), "ουτε")
        XCTAssertEqual(Greek.decode(Phonetics.key(Greek.key(Greek.encode("Ελλάδα")!))), "ελαδα")
    }

    func testEncodeComposesDecomposedInput() {
        XCTAssertEqual(Greek.encode("α\u{0301}"), Greek.encode("ά"))
        XCTAssertNil(Greek.encode("abc"))
    }

    func testCase() {
        XCTAssertTrue(Greek.isAllCaps(Greek.encode("ΓΕΙΑ")!))
        XCTAssertFalse(Greek.isAllCaps(Greek.encode("Γεια")!))
        XCTAssertEqual(Greek.decode(Greek.applyCase(of: Greek.encode("Καλημερα")!, to: Greek.encode("καλημέρα")!)), "Καλημέρα")
        XCTAssertEqual(Greek.decode(Greek.applyCase(of: Greek.encode("αθηνα")!, to: Greek.encode("Αθήνα")!)), "αθήνα")
    }

    func testWordBufferDeadKeys() {
        var b = WordBuffer()
        b.append("κ"); b.append("α"); b.append("λ")
        b.pendingAccent = .tonos
        b.append("ο")
        XCTAssertEqual(b.text, "καλό")
        b.reset()
        b.append("π"); b.append("ρ"); b.append("ο")
        b.pendingAccent = .dialytika
        b.append("ι")
        XCTAssertEqual(b.text, "προϊ")
        b.deleteBackward()
        XCTAssertEqual(b.text, "προ")
        XCTAssertEqual(WordBuffer.deadAccent(for: "΄"), .tonos)
        XCTAssertEqual(WordBuffer.deadAccent(for: "¨"), .dialytika)
    }

    func testLetterHelpers() {
        XCTAssertTrue(Greek.sameLetters("καλημέρα", "ΚΑΛΗΜΕΡΑ"))
        XCTAssertTrue(Greek.lettersStart("καλημερα", with: "καλημέ"))
        XCTAssertFalse(Greek.lettersStart("καλημερα", with: "καλος"))
    }

    func testTokenizer() {
        let t = Tokenizer.greekWords(in: "Γεια σου, abcδεf κόσμε!")
        XCTAssertEqual(t.map(\.word), ["Γεια", "σου", "κόσμε"])
    }
}
