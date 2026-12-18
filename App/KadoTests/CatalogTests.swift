import Foundation
import Testing

private final class TestBundle: NSObject {}

private struct CatalogCoverage: Decodable {
  let catalog: Catalog
  let extractions: [Extraction]

  struct Catalog: Decodable {
    let strings: [String: Entry]
  }

  struct Entry: Decodable {
    let localizations: [String: Translation]?
  }

  struct Translation: Decodable {
    let stringUnit: Unit?
    let variations: Variations?

    struct Unit: Decodable {
      let value: String
      var filled: Bool { !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    struct Variations: Decodable {
      let plural: [String: Translation]?
    }

    func isComplete(in language: String) -> Bool {
      if let stringUnit { return stringUnit.filled }
      guard let forms = variations?.plural, forms["other"] != nil,
        language != "en" || forms["one"] != nil
      else { return false }
      return forms.values.allSatisfy { $0.stringUnit?.filled == true }
    }
  }

  struct Extraction: Decodable {
    let tables: [String: [Key]]

    struct Key: Decodable {
      let key: String
    }
  }
}

struct CatalogTests {
  @Test(arguments: ["en", "ja"])
  func everyCompilerKeyHasATranslationAndShipsInTheApp(_ language: String) throws {
    let bundle = Bundle(for: TestBundle.self)
    let url = try #require(bundle.url(forResource: "CatalogCoverage", withExtension: "json"))
    let coverage = try JSONDecoder().decode(CatalogCoverage.self, from: Data(contentsOf: url))
    let keys = Set(
      coverage.extractions.flatMap { $0.tables["Localizable", default: []].map(\.key) })
    try #require(keys.isEmpty == false)
    let languages = Set(
      coverage.catalog.strings.values.flatMap { entry in
        Array((entry.localizations ?? [:]).keys)
      })
    #expect(languages == ["en", "ja"])
    #expect(Set(Bundle.main.localizations).subtracting(["Base"]) == languages)
    let translations = coverage.catalog.strings.compactMapValues { $0.localizations?[language] }
    #expect(translations[", "]?.stringUnit?.value == (language == "ja" ? "、" : ", "))
    #expect(translations[". "]?.stringUnit?.value == (language == "ja" ? "。" : ". "))
    let translated = Set(translations.filter { $0.value.isComplete(in: language) }.keys)
    #expect(keys.subtracting(translated).isEmpty)
    let directory = Bundle.main.bundleURL.appending(path: "\(language).lproj")
    var shipped = Set<String>()
    for ext in ["strings", "stringsdict"] {
      let file = directory.appending(path: "Localizable.\(ext)")
      guard FileManager.default.fileExists(atPath: file.path) else { continue }
      let entries = try PropertyListSerialization.propertyList(
        from: Data(contentsOf: file), format: nil)
      shipped.formUnion(try #require(entries as? [String: Any]).keys)
    }
    #expect(keys.subtracting(shipped).isEmpty)
  }
}
