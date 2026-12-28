import Foundation

enum HTVAppleSharedBundle {
    static let bundle: Bundle = .module
}

func appLocalized(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .module)
}
