import Foundation

// MARK: - Vocabulary: how to spell what a model misspells
//
// `~/.voicely/vocabulary.txt`, the same file and format as Voicely for Windows:
//
//     # Term: what the model writes instead, comma-separated; * takes any ending
//     Jira: джира, джир*
//     PR: пиар, пиара
//
// Every alias a model wrote is rewritten into its term: whole words, any case,
// longest alias first. It applies to the text of every model, in dictation,
// calls and files. (Parakeet's CTC boosting, `--vocabulary`, is a separate,
// CLI-only mechanism: see `ParakeetVocabulary`.)

public enum Vocabulary {
    public static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".voicely/vocabulary.txt")

    public static let template = """
        # Term: what the model writes instead, comma-separated; * takes any ending
        # Jira: джира, джир*
        # PR: пиар, пиара

        """

    public struct Rule: @unchecked Sendable {
        let pattern: NSRegularExpression
        let term: String
    }

    /// Rules from "Term: alias, alias*" lines; `#` starts a comment line.
    public static func rules(from text: String) -> [Rule] {
        var rules: [(length: Int, rule: Rule)] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces.union(["\u{FEFF}"]))
            guard !line.isEmpty, !line.hasPrefix("#"), let colon = line.firstIndex(of: ":") else { continue }
            let term = line[..<colon].trimmingCharacters(in: .whitespaces)
            guard !term.isEmpty else { continue }
            for alias in line[line.index(after: colon)...].split(separator: ",") {
                let alias = alias.trimmingCharacters(in: .whitespaces)
                let anyEnding = alias.hasSuffix("*")
                let words = alias.dropLast(anyEnding ? 1 : 0).split(separator: " ")
                    .map { NSRegularExpression.escapedPattern(for: String($0)) }
                guard !words.isEmpty else { continue }
                let pattern = "(?<!\\w)" + words.joined(separator: "\\s+") + (anyEnding ? "\\w*" : "(?!\\w)")
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                    continue
                }
                rules.append((alias.count, Rule(pattern: regex, term: term)))
            }
        }
        // Stable sort: equally long aliases keep their file order.
        return rules.enumerated()
            .sorted { ($0.element.length, $1.offset) > ($1.element.length, $0.offset) }
            .map(\.element.rule)
    }

    /// The rules in `fileURL`; none when the file is missing.
    // shortcut: the file is read and compiled on every call, fine for a few
    // hundred aliases; cache by modification date if a vocabulary grows large.
    public static func savedRules() -> [Rule] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        return rules(from: text)
    }

    public static func apply(_ text: String, rules: [Rule]) -> String {
        guard !rules.isEmpty, !text.isEmpty else { return text }
        let out = NSMutableString(string: text)
        for rule in rules {
            let matches = rule.pattern.matches(in: out as String, range: NSRange(location: 0, length: out.length))
            for match in matches.reversed() {
                // A sentence that began with the alias still begins with a capital.
                let startsUpper = out.substring(with: match.range).first?.isUppercase == true
                let term = startsUpper ? rule.term.prefix(1).uppercased() + rule.term.dropFirst() : rule.term
                out.replaceCharacters(in: match.range, with: term)
            }
        }
        return out as String
    }
}

extension WhisperTranscription {
    /// This transcription with the saved vocabulary applied to its text and segments.
    func applyingSavedVocabulary() -> WhisperTranscription {
        let rules = Vocabulary.savedRules()
        guard !rules.isEmpty else { return self }
        return WhisperTranscription(
            text: Vocabulary.apply(text, rules: rules),
            segments: segments.map {
                WhisperSegment(start: $0.start, end: $0.end, text: Vocabulary.apply($0.text, rules: rules))
            },
            detectedLanguage: detectedLanguage
        )
    }
}
