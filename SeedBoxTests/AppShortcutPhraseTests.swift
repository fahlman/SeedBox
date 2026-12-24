import XCTest

/// Siri takes the phrases for the user's language from `AppShortcuts.xcstrings`.
/// A phrase that is missing there works only in English.
final class AppShortcutPhraseTests: XCTestCase {
    private let translatedLocales = ["de", "es", "fr", "it", "ja", "ko", "nl", "pt-BR", "zh-Hans"]

    func testPhraseCatalogMatchesThePhrasesInTheCode() throws {
        let catalog = try loadPhraseCatalog()
        let phraseLists = try phraseListsInTheCode()

        XCTAssertFalse(phraseLists.isEmpty)
        // The catalog files each list under its first phrase.
        XCTAssertEqual(Set(catalog.keys), Set(phraseLists.compactMap(\.first)))
        for phrases in phraseLists {
            let firstPhrase = try XCTUnwrap(phrases.first)
            XCTAssertEqual(catalog[firstPhrase]?["en"], phrases)
        }
    }

    func testEveryPhraseIsTranslatedAndNamesTheApp() throws {
        for (firstPhrase, phrasesByLocale) in try loadPhraseCatalog() {
            let englishPhrases = try XCTUnwrap(phrasesByLocale["en"], firstPhrase)
            for locale in translatedLocales {
                let phrases = try XCTUnwrap(phrasesByLocale[locale], "\(firstPhrase) missing \(locale)")
                XCTAssertEqual(phrases.count, englishPhrases.count, "\(firstPhrase) in \(locale)")
                XCTAssertTrue(Set(phrases).isDisjoint(with: englishPhrases), "\(firstPhrase) in \(locale)")
                for phrase in phrases {
                    // Every phrase has to name the app.
                    XCTAssertEqual(phrase.ranges(of: "${applicationName}").count, 1, phrase)
                }
            }
        }
    }

    private var appSourceURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("SeedBox", isDirectory: true)
    }

    /// The phrases for each language, by the first English phrase.
    private func loadPhraseCatalog() throws -> [String: [String: [String]]] {
        let data = try Data(contentsOf: appSourceURL.appendingPathComponent("Resources/AppShortcuts.xcstrings"))
        return try JSONDecoder().decode(PhraseCatalog.self, from: data).strings.mapValues { entry in
            entry.localizations.mapValues(\.stringSet.values)
        }
    }

    private func phraseListsInTheCode() throws -> [[String]] {
        let source = try String(
            contentsOf: appSourceURL.appendingPathComponent("App/SeedBoxShortcuts.swift"),
            encoding: .utf8
        )
        return source.matches(of: /phrases: \[([^\]]*)\]/).map { list in
            list.output.1.matches(of: /"([^"]*)"/).map { phrase in
                phrase.output.1.replacing(#"\(.applicationName)"#, with: "${applicationName}")
            }.map(String.init)
        }
    }
}

private struct PhraseCatalog: Decodable {
    struct Entry: Decodable {
        var localizations: [String: Localization]
    }

    struct Localization: Decodable {
        var stringSet: StringSet
    }

    struct StringSet: Decodable {
        var values: [String]
    }

    var strings: [String: Entry]
}
