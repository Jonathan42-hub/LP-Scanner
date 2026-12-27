#if !SWIFTBROWSER
import AppIntents
#endif
import SwiftUI

/// Einmalige Einrichtung: Zweimal auf die iPhone-Rückseite tippen kopiert den nächsten Text.
struct SchnellEinfuegenAnsicht: View {
    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "hand.tap.fill").font(.system(size: 46)).foregroundStyle(Farbe.akzent)
                    Text("Ohne App-Wechsel einfügen").font(.title2.bold())
                    Text("Bleib in Vinted, eBay oder Kleinanzeigen. Tippe zweimal auf die Rückseite deines iPhones, und der nächste Text liegt in der Zwischenablage.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section("1. Kurzbefehl anlegen") {
                schritt(1, "Öffne die App „Kurzbefehle“ und tippe auf „Plus“.")
                schritt(2, "Suche nach „Nächster Inseratstext“ und füge die Aktion hinzu.")
                schritt(3, "Füge darunter „In die Zwischenablage kopieren“ hinzu.")
                schritt(4, "Nenne ihn „Nächster Text“ und sichere ihn.")
                #if !SWIFTBROWSER
                ShortcutsLink().frame(maxWidth: .infinity)
                #endif
            }
            Section("2. Mit der Rückseite verbinden") {
                schritt(1, "Öffne „Einstellungen → Bedienungshilfen → Tippen → Auf Rückseite tippen“.")
                schritt(2, "Wähle „Doppeltippen“ und dann „Nächster Text“.")
            }
            Section("So benutzt du es") {
                schritt(1, "Bereite im LP-Scanner ein Inserat vor und öffne die Plattform. Der Titel ist schon kopiert.")
                schritt(2, "Füge den Titel ein und tippe zweimal auf die Rückseite. Jetzt ist die Beschreibung kopiert.")
                schritt(3, "Noch einmal zweimal tippen, dann ist der Preis kopiert.")
            }
        }
        .navigationTitle("Schnell einfügen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func schritt(_ nr: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(nr)").font(.subheadline.bold()).foregroundStyle(Farbe.akzent).frame(width: 18)
            Text(text)
        }
    }
}
