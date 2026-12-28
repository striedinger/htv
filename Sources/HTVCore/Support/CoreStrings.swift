import Foundation

enum HTVCoreBundle {
    static let bundle: Bundle = .module
}

func coreLocalized(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .module)
}
