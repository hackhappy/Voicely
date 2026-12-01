import XCTest
@testable import VoicelyCore

final class VocabularyTests: XCTestCase {
    private let rules = Vocabulary.rules(from: """
        \u{FEFF}# Term: what the model writes instead
        Jira: джира, джир*
        PR: пиар, пиара
        story points: стори поинт*
        pr-works: пиарворкс, пиар воркс
        Kubernetes
        """)

    func testAliasBecomesTermWholeWordsAnyCase() {
        XCTAssertEqual(
            Vocabulary.apply("Сделай пиар и закрой тикет в ДЖИРЕ.", rules: rules),
            "Сделай PR и закрой тикет в Jira.")
        // "пиар" inside another word is left alone.
        XCTAssertEqual(Vocabulary.apply("Это пиарщик.", rules: rules), "Это пиарщик.")
    }

    func testStarTakesAnyEndingAndAliasesMaySpanWords() {
        XCTAssertEqual(
            Vocabulary.apply("Подними стори поинты до пяти.", rules: rules),
            "Подними story points до пяти.")
    }

    func testLongestAliasWins() {
        XCTAssertEqual(Vocabulary.apply("Подними пиар воркс.", rules: rules), "Подними pr-works.")
    }

    func testSentenceStartKeepsItsCapital() {
        XCTAssertEqual(Vocabulary.apply("Джира упала.", rules: rules), "Jira упала.")
        XCTAssertEqual(Vocabulary.apply("Пиарворкс готов.", rules: rules), "Pr-works готов.")
    }

    func testNoRulesLeavesTextAlone() {
        XCTAssertEqual(Vocabulary.apply("пиар", rules: []), "пиар")
        XCTAssertTrue(Vocabulary.rules(from: "# only a comment\nKubernetes\n").isEmpty)
    }
}

final class PhraseCutterTests: XCTestCase {
    /// `seconds` of a 220 Hz tone at speech level, or of silence.
    private func audio(_ seconds: Double, speech: Bool) -> [Float] {
        (0..<Int(seconds * 16000)).map { speech ? 0.1 * sin(Float($0) * 2 * .pi * 220 / 16000) : 0 }
    }

    func testCutsInTheMiddleOfAPauseAndCoversEverything() {
        let samples = audio(1, speech: true) + audio(0.6, speech: false) + audio(1, speech: true)
        let phrases = PhraseCutter.cut(samples)

        XCTAssertEqual(phrases.count, 2)
        XCTAssertEqual(phrases[0].lowerBound, 0)
        XCTAssertEqual(phrases[0].upperBound, phrases[1].lowerBound)
        XCTAssertEqual(phrases[1].upperBound, samples.count)
        XCTAssertEqual(Double(phrases[0].upperBound) / 16000, 1.3, accuracy: 0.05)
    }

    func testShortPauseAndEdgeSilenceDoNotCut() {
        let short = audio(1, speech: true) + audio(0.3, speech: false) + audio(1, speech: true)
        XCTAssertEqual(PhraseCutter.cut(short), [0..<short.count])

        let edges = audio(1, speech: false) + audio(1, speech: true) + audio(1, speech: false)
        XCTAssertEqual(PhraseCutter.cut(edges), [0..<edges.count])
    }

    func testSilenceAndEmptyStayWhole() {
        let silence = audio(2, speech: false)
        XCTAssertEqual(PhraseCutter.cut(silence), [0..<silence.count])
        XCTAssertEqual(PhraseCutter.cut([]), [0..<0])
    }
}
