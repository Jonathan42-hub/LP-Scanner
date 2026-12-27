import SwiftUI

@main
struct LPScannerApp: App {
    @StateObject private var sammlung = Sammlung()
    @StateObject private var zugang = Zugang()

    init() {
        // Coverbilder auf dem iPhone behalten, damit sie beim nächsten Mal sofort da sind.
        URLCache.shared = URLCache(memoryCapacity: 40_000_000, diskCapacity: 300_000_000)
    }

    var body: some Scene {
        WindowGroup {
            Hauptansicht()
                .environmentObject(sammlung)
                .environmentObject(zugang)
                .tint(Farbe.akzent)
        }
    }
}

/// Hält den Discogs-Token und die Verbindung dazu.
@MainActor
final class Zugang: ObservableObject {
    @Published private(set) var datenbank: (any Plattendatenbank)?
    @Published private(set) var token = ""

    init() {
        #if SWIFTBROWSER
        datenbank = Vorfuehrdaten()
        token = "vorschau"
        #else
        token = Schluesselbund.lesen("discogs") ?? ""
        datenbank = token.isEmpty ? nil : Discogs(token: token, datei: Discogs.standarddatei)
        #endif
    }

    /// Prüft den Token mit einer echten Anfrage und speichert ihn nur, wenn er funktioniert.
    func anmelden(_ eingabe: String) async throws {
        let neu = eingabe.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !neu.isEmpty else { throw DiscogsFehler.keinToken }
        // Ohne Zwischenspeicher prüfen. Sonst käme die Antwort vom iPhone statt von Discogs
        // und auch ein falscher Token sähe gültig aus.
        _ = try await Discogs(token: neu).suche(text: "vinyl")
        guard Schluesselbund.speichern(neu, als: "discogs") else { throw Speicherfehler() }
        token = neu
        datenbank = Discogs(token: neu, datei: Discogs.standarddatei)
    }

    func abmelden() {
        Schluesselbund.speichern("", als: "discogs")
        token = ""
        datenbank = nil
    }

    struct Speicherfehler: LocalizedError {
        var errorDescription: String? { "Der Token stimmt, konnte aber nicht im Schlüsselbund gespeichert werden." }
    }
}

struct Hauptansicht: View {
    @EnvironmentObject private var sammlung: Sammlung
    @Environment(\.scenePhase) private var phase
    @State private var reiter = 0
    @AppStorage("darstellung") private var darstellung = Darstellung.automatisch

    private var schema: ColorScheme? {
        switch darstellung {
        case .automatisch: return nil
        case .hell: return .light
        case .dunkel: return .dark
        }
    }

    var body: some View {
        TabView(selection: $reiter) {
            ScannerAnsicht(aktiv: reiter == 0, zuEinstellungen: { reiter = 2 })
                .tabItem { Label("Scannen", systemImage: "viewfinder") }.tag(0)
            SammlungAnsicht(zumScanner: { reiter = 0 })
                .tabItem { Label("Sammlung", systemImage: "square.stack") }.tag(1)
            EinstellungenAnsicht()
                .tabItem { Label("Einstellungen", systemImage: "gearshape") }.tag(2)
        }
        .preferredColorScheme(schema)
        .onChange(of: phase) { _, neu in if neu != .active { sammlung.sofortSchreiben() } }
    }
}
