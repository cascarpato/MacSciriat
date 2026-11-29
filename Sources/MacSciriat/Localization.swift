import Foundation

/// Stringa localizzata per il codice fuori dalle viste SwiftUI.
/// La chiave è il testo italiano; le traduzioni stanno in Resources/<lingua>.lproj/Localizable.strings.
func L(_ value: String.LocalizationValue) -> String {
    String(localized: value)
}
