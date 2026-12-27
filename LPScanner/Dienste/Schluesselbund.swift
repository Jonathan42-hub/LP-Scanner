import Foundation
import Security

/// Legt den Discogs-Token verschlüsselt im Schlüsselbund des iPhones ab,
/// nicht im Programmcode und nicht in einer Datei.
enum Schluesselbund {
    private static let dienst = "de.haecker.lpscanner"

    private static func abfrage(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: dienst,
         kSecAttrAccount as String: name]
    }

    static func lesen(_ name: String) -> String? {
        var frage = abfrage(name)
        frage[kSecReturnData as String] = true
        frage[kSecMatchLimit as String] = kSecMatchLimitOne
        var ergebnis: CFTypeRef?
        guard SecItemCopyMatching(frage as CFDictionary, &ergebnis) == errSecSuccess,
              let daten = ergebnis as? Data else { return nil }
        return String(data: daten, encoding: .utf8)
    }

    @discardableResult
    static func speichern(_ wert: String, als name: String) -> Bool {
        SecItemDelete(abfrage(name) as CFDictionary)
        guard !wert.isEmpty else { return true }
        var neu = abfrage(name)
        neu[kSecValueData as String] = Data(wert.utf8)
        neu[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(neu as CFDictionary, nil) == errSecSuccess
    }
}
