#if !SWIFTBROWSER
import AppIntents
import Foundation

/// Liefert den nächsten Inseratstext an die Kurzbefehle-App.
/// Zusammen mit „Auf Rückseite tippen“ geht das, ohne Vinted oder Kleinanzeigen zu verlassen.
struct NaechsterTextAktion: AppIntent {
    static let title: LocalizedStringResource = "Nächster Inseratstext"
    static let description = IntentDescription("Gibt nacheinander Beschreibung, Preis und Titel deines vorbereiteten Inserats aus.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard let text = Einstellablauf().naechsterText() else { throw KeinInserat() }
        return .result(value: text)
    }

    struct KeinInserat: Error, CustomLocalizedStringResourceConvertible {
        var localizedStringResource: LocalizedStringResource { "Bereite zuerst im LP-Scanner ein Inserat vor." }
    }
}

struct LPKurzbefehle: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NaechsterTextAktion(), phrases: ["Nächster Text aus \(.applicationName)"],
                    shortTitle: "Nächster Inseratstext", systemImageName: "doc.on.clipboard")
    }
}
#endif
