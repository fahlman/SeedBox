import XCTest

final class LocalizationCatalogTests: XCTestCase {
    private let expectedLocales = [
        "en",
        "de",
        "es",
        "fr",
        "it",
        "ja",
        "ko",
        "nl",
        "pt-BR",
        "zh-Hans"
    ]

    /// Names and symbols that are the same in every language. Any other string
    /// that matches the English everywhere was never translated.
    private let stringsSharedByEveryLanguage: Set<String> = [
        "—",
        "Content Patcher",
        "CurseForge",
        "GitHub",
        "ModDrop",
        "Nexus",
        "SMAPI",
        "Seed Box"
    ]

    /// Japanese, Korean, and Chinese say one and many the same way.
    private let localesWithASingularForm = ["en", "de", "es", "fr", "it", "nl", "pt-BR"]

    /// Counts that need no singular form.
    private let countsWithoutASingularForm: Set<String> = [
        // Limits and codes that are never 1.
        "%lld of %lld shown",
        "Choose no more than %lld mod folders or ZIP archives at once.",
        "Couldn't import %@ because it contains more than %lld files.",
        "Couldn't import this selection because it contains more than %lld files.",
        "Recently Added and Recently Updated show the mods you added or updated in the last %lld days.",
        "SMAPI update service returned HTTP %lld.",
        "The file is larger than the %lld-byte safety limit.",
        // The code has a separate text for one.
        "%lld archived mods, %@",
        "%lld required + %lld optional deps",
        "%lld required + 1 optional dep",
        "1 required + %lld optional deps",
        "Applying %@ will leave %lld mods with missing required dependencies. Apply anyway?\n\n%@",
        "Delete %lld Archived Mods Permanently?",
        "Deleted %lld archived mods.",
        "Moved %lld original files to the Trash. Could not move %lld original files.",
        "Moved %lld original files to the Trash. Could not move 1 original file.",
        "Moved 1 original file to the Trash. Could not move %lld original files."
    ]

    func testStringCatalogContainsEverySupportedLocale() throws {
        let catalog = try loadStringCatalog()
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])

        for (key, rawEntry) in strings {
            let entry = try XCTUnwrap(rawEntry as? [String: Any], key)
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)

            for locale in expectedLocales {
                let localization = try XCTUnwrap(localizations[locale] as? [String: Any], "\(key) missing \(locale)")
                let values = localizedValues(in: localization)
                XCTAssertFalse(values.isEmpty, "\(key) missing \(locale) value")
                for value in values {
                    XCTAssertFalse(value.text.isEmpty, "\(key) has an empty \(locale) value")
                }
            }
        }
    }

    /// `xcodebuild` doesn't add new strings to the catalog, and a string that is
    /// missing from it stays in English in every language.
    func testStringCatalogContainsEveryStringInTheCode() throws {
        let catalog = try loadStringCatalog()
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
        let catalogTexts = Set(strings.keys.map { $0.replacing(/%@|%lld/, with: "%") })
        let files = try XCTUnwrap(
            FileManager.default.enumerator(at: appSourceURL, includingPropertiesForKeys: nil)
        )
        var textCount = 0

        for case let fileURL as URL in files where fileURL.pathExtension == "swift" {
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            for text in localizedTexts(in: source) {
                textCount += 1
                XCTAssertTrue(
                    catalogTexts.contains(text),
                    "\(fileURL.lastPathComponent): \"\(text)\" isn't in the string catalog"
                )
            }
        }

        XCTAssertGreaterThan(textCount, 0)
    }

    func testStringCatalogTranslatesEveryStringThatIsNotAName() throws {
        let catalog = try loadStringCatalog()
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])

        for (key, rawEntry) in strings where !stringsSharedByEveryLanguage.contains(key) {
            let entry = try XCTUnwrap(rawEntry as? [String: Any], key)
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)
            let textsByLocale = try expectedLocales.map { locale in
                let localization = try XCTUnwrap(localizations[locale] as? [String: Any], "\(key) missing \(locale)")
                return Set(localizedValues(in: localization).map(\.text))
            }

            XCTAssertGreaterThan(Set(textsByLocale).count, 1, "\(key) is still in English in every language")
        }
    }

    func testStringCatalogHasTranslatorContextForEveryString() throws {
        let catalog = try loadStringCatalog()
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])

        for (key, rawEntry) in strings {
            let entry = try XCTUnwrap(rawEntry as? [String: Any], key)
            let comment = try XCTUnwrap(entry["comment"] as? String, "\(key) is missing translator context")
            XCTAssertFalse(comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(key) has empty translator context")
        }
    }

    func testStringCatalogLocalizedPlaceholdersMatchSource() throws {
        let catalog = try loadStringCatalog()
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])

        for (key, rawEntry) in strings {
            let expected = placeholders(inSource: key)
            let entry = try XCTUnwrap(rawEntry as? [String: Any], key)
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)

            for locale in expectedLocales {
                let localization = try XCTUnwrap(localizations[locale] as? [String: Any], "\(key) missing \(locale)")
                for value in localizedValues(in: localization) {
                    XCTAssertTrue(
                        localizedPlaceholders(
                            in: value.text,
                            match: expected,
                            allowsMissingNumericPlaceholders: value.isSingular
                        ),
                        "\(key) has mismatched \(locale) placeholders in \(value.text)"
                    )
                }
            }
        }
    }

    func testEveryCountHasASingularForm() throws {
        let catalog = try loadStringCatalog()
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])

        for (key, rawEntry) in strings where key.contains("%lld") && !countsWithoutASingularForm.contains(key) {
            let entry = try XCTUnwrap(rawEntry as? [String: Any], key)
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)

            for locale in localesWithASingularForm {
                let localization = try XCTUnwrap(localizations[locale] as? [String: Any], "\(key) missing \(locale)")
                XCTAssertTrue(
                    localizedValues(in: localization).contains { $0.isSingular },
                    "\(key) has no \(locale) text for one"
                )
            }
        }
    }

    /// French and Brazilian Portuguese use the singular for 0 too, so a singular
    /// text with a written 1 would say 1 when there are none.
    func testSingularFormsThatAlsoMeanZeroShowTheNumber() throws {
        let catalog = try loadStringCatalog()
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])

        for (key, rawEntry) in strings {
            let entry = try XCTUnwrap(rawEntry as? [String: Any], key)
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)

            for locale in ["fr", "pt-BR"] {
                let localization = try XCTUnwrap(localizations[locale] as? [String: Any], "\(key) missing \(locale)")
                for value in localizedValues(in: localization) where value.isSingular {
                    XCTAssertFalse(
                        value.text.contains(/\b1\b(?!\$)/),
                        "\(key) always says 1 in \(locale): \(value.text)"
                    )
                }
            }
        }
    }

    /// Finder takes the name of a file's kind from its own catalog.
    func testFileKindsAreTranslated() throws {
        let infoData = try Data(contentsOf: appSourceURL.appendingPathComponent("Info.plist"))
        let info = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any]
        )
        let exportedTypes = try XCTUnwrap(info["UTExportedTypeDeclarations"] as? [[String: Any]])
        let documentTypes = try XCTUnwrap(info["CFBundleDocumentTypes"] as? [[String: Any]])
        let names = exportedTypes.map { $0["UTTypeDescription"] as? String }
            + documentTypes.map { $0["CFBundleTypeName"] as? String }
        let catalog = try loadStringCatalog(named: "InfoPlist")
        let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])

        XCTAssertFalse(names.isEmpty)
        for name in names {
            let name = try XCTUnwrap(name)
            let entry = try XCTUnwrap(strings[name], "\(name) isn't in the catalog")
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: [String: Any]])
            let texts = expectedLocales.compactMap { locale in
                localizations[locale].flatMap(text(of:))
            }
            XCTAssertEqual(texts.count, expectedLocales.count, name)
            XCTAssertGreaterThan(Set(texts).count, 1, "\(name) is still in English in every language")
        }
    }

    private var appSourceURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("SeedBox", isDirectory: true)
    }

    private func loadStringCatalog(named name: String = "Localizable") throws -> [String: Any] {
        let catalogURL = appSourceURL
            .appendingPathComponent("Resources")
            .appendingPathComponent("\(name).xcstrings")
        let data = try Data(contentsOf: catalogURL)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// Each string literal that the code sends for translation, with `%` in place
    /// of every interpolated value.
    private func localizedTexts(in source: String) -> [String] {
        source.matches(
            of: /(?:localized:|shortTitle:|(?:LocalizedStringResource|TypeDisplayRepresentation) =|(?:IntentDescription|@Parameter|TextField)\((?:title:)?)\s*"/
        ).map { match in
            var text = ""
            var isEscaped = false
            var openParenthesisCount = 0

            for character in source[match.range.upperBound...] {
                if openParenthesisCount > 0 {
                    if character == "(" {
                        openParenthesisCount += 1
                    } else if character == ")" {
                        openParenthesisCount -= 1
                    }
                } else if isEscaped {
                    isEscaped = false
                    if character == "(" {
                        openParenthesisCount = 1
                        text.append("%")
                    } else {
                        text.append(character == "n" ? "\n" : character)
                    }
                } else if character == "\\" {
                    isEscaped = true
                } else if character == "\"" {
                    break
                } else {
                    text.append(character)
                }
            }
            return text
        }
    }

    private func placeholders(inSource source: String) -> [Int: String] {
        let matches = source.matches(of: /%@|%lld/)
        return Dictionary(uniqueKeysWithValues: matches.enumerated().map { index, match in
            let kind = String(match.output) == "%@" ? "@" : "lld"
            return (index + 1, kind)
        })
    }

    private func localizedValues(in localization: [String: Any]) -> [(text: String, isSingular: Bool)] {
        guard let value = text(of: localization) else {
            return pluralTexts(in: localization).map { ($0.value, $0.key == "one") }
        }
        guard let substitutions = localization["substitutions"] as? [String: [String: Any]] else {
            return [(value, false)]
        }

        // A text with several counts gives each its own plural forms.
        return ["one", "other"].map { category in
            let text = substitutions.reduce(value) { text, substitution in
                let position = substitution.value["argNum"] as? Int ?? 0
                let count = pluralTexts(in: substitution.value)[category] ?? ""
                return text.replacing(
                    "%#@\(substitution.key)@",
                    with: count.replacing("%arg", with: "%\(position)$lld")
                )
            }
            return (text, category == "one")
        }
    }

    private func pluralTexts(in localization: [String: Any]) -> [String: String] {
        let variations = localization["variations"] as? [String: Any]
        let plural = variations?["plural"] as? [String: [String: Any]]
        return plural?.compactMapValues(text(of:)) ?? [:]
    }

    private func text(of localization: [String: Any]) -> String? {
        let stringUnit = localization["stringUnit"] as? [String: Any]
        return stringUnit?["value"] as? String
    }

    private func localizedPlaceholders(
        in value: String,
        match expected: [Int: String],
        allowsMissingNumericPlaceholders: Bool
    ) -> Bool {
        let positional = value.matches(of: /%(\d+)\$(@|lld)/).map { match in
            (Int(match.output.1) ?? -1, String(match.output.2))
        }

        let actual: [(Int, String)]
        if positional.isEmpty {
            actual = value.matches(of: /%(@|lld)/).enumerated().map { index, match in
                (index + 1, String(match.output.1))
            }
        } else {
            actual = positional
        }

        guard !expected.isEmpty else {
            return actual.isEmpty
        }

        var seen: [Int: String] = [:]
        for (position, kind) in actual {
            guard expected[position] == kind else {
                return false
            }
            seen[position] = kind
        }

        return expected.allSatisfy { position, kind in
            if allowsMissingNumericPlaceholders && kind == "lld" {
                return true
            }
            return seen[position] != nil
        }
    }
}
