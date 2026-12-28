import Foundation
@testable import HTVAppleShared
@testable import HTVCore
import Testing

@Suite("Localization")
struct LocalizationTests {
    private static let supportedLanguages = ["en", "es", "fr", "de", "pt-BR", "zh-Hans"]

    @Test("HTVAppleShared resolves translations for all supported languages", arguments: supportedLanguages)
    func appSharedResolvesLanguage(language: String) throws {
        let lproj = try #require(HTVAppleSharedBundle.bundle.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: lproj))
        let value = bundle.localizedString(forKey: "All Channels", value: nil, table: "Localizable")
        #expect(!value.isEmpty)
        if language != "en" {
            #expect(value != "All Channels")
        }

        let privacyBody = bundle.localizedString(forKey: "privacy.body.device", value: nil, table: "Localizable")
        #expect(!privacyBody.isEmpty)
        #expect(privacyBody != "privacy.body.device")
    }

    @Test("HTVCore resolves translations for all supported languages", arguments: supportedLanguages)
    func coreResolvesLanguage(language: String) throws {
        let lproj = try #require(HTVCoreBundle.bundle.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: lproj))
        let value = bundle.localizedString(forKey: "This playlist has already been added.", value: nil, table: "Localizable")
        #expect(!value.isEmpty)
        if language != "en" {
            #expect(value != "This playlist has already been added.")
        }
    }
}
