import Foundation

public extension String {
    var htvSearchQuery: String {
        let droppedScalars = CharacterSet(charactersIn: "\u{FFFC}\u{200B}\u{200C}\u{200D}\u{FEFF}")
        let cleanedScalars = unicodeScalars.filter { scalar in
            !droppedScalars.contains(scalar) && !CharacterSet.controlCharacters.contains(scalar)
        }
        return String(String.UnicodeScalarView(cleanedScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}
