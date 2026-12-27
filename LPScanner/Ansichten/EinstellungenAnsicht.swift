import SwiftUI
import UniformTypeIdentifiers

struct EinstellungenAnsicht: View {
    @EnvironmentObject private var zugang: Zugang
    @EnvironmentObject private var sammlung: Sammlung
    @AppStorage("darstellung") private var darstellung = Darstellung.automatisch
    @State private var eingabe = ""
    @State private var prueft = false
    @State private var fehler: String?
    @State private var importOffen = false
    @State private var importMeldung: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $darstellung) {
                        ForEach(Darstellung.allCases) { Text($0.name).tag($0) }
                    } label: {
                        HStack(spacing: 14) { Symbolkachel(symbol: "circle.lefthalf.filled", farbe: .indigo); Text("Darstellung") }
                    }
                    NavigationLink { PreisfarbenAnsicht() } label: {
                        HStack(spacing: 14) { Symbolkachel(symbol: "paintpalette.fill", farbe: .orange); Text("Preisfarben") }
                    }
                    NavigationLink { SchnellEinfuegenAnsicht() } label: {
                        HStack(spacing: 14) { Symbolkachel(symbol: "hand.tap.fill", farbe: .blue); Text("Schnell einfügen") }
                    }
                }
                discogs
                sicherung
                Section {
                    Text("Diese App nutzt die Schnittstelle von Discogs, gehört aber nicht zu Discogs und wird nicht von Discogs unterstützt. Discogs ist eine Marke der Zink Media, LLC.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Einstellungen")
        }
    }

    @ViewBuilder private var discogs: some View {
        Section {
            if zugang.token.isEmpty {
                Link("1. Discogs öffnen und Token erstellen", destination: URL(string: "https://www.discogs.com/settings/developers")!)
                SecureField("2. Token hier einfügen", text: $eingabe)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button { Task { await anmelden() } } label: {
                    HStack { Text("3. Prüfen und speichern"); if prueft { Spacer(); ProgressView() } }
                }
                .disabled(eingabe.isEmpty || prueft)
                if let fehler { Text(fehler).foregroundStyle(Color.red) }
            } else {
                Label("Verbunden", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Button("Token entfernen", role: .destructive) { zugang.abmelden() }
            }
        } header: { Text("Discogs") } footer: {
            Text(zugang.token.isEmpty
                 ? "Der Token ist kostenlos. Er weist deine Anfragen aus und bleibt verschlüsselt auf diesem iPhone."
                 : "Für Preise je Zustand fülle bei Discogs einmal die Verkäufer-Einstellungen aus.")
        }
    }

    private var sicherung: some View {
        Section {
            if !sammlung.platten.isEmpty {
                Teilen(titel: "Sicherung speichern", symbol: "square.and.arrow.up") { sammlung.sicherungsdatei() }
                Teilen(titel: "Als Tabelle für Excel", symbol: "tablecells") { sammlung.tabelle() }
            }
            Button { importOffen = true } label: { Label("Sicherung einlesen", systemImage: "square.and.arrow.down") }
            if let importMeldung { Text(importMeldung).foregroundStyle(.secondary) }
        } header: { Text("Sammlung sichern") } footer: {
            Text("Beim wöchentlichen Neuaufspielen bleibt die Sammlung erhalten. Löschst du die App, ist sie weg. Speichere deshalb ab und zu eine Sicherung.")
        }
        .fileImporter(isPresented: $importOffen, allowedContentTypes: [.json]) { ergebnis in
            do {
                let url = try ergebnis.get()
                let zugriff = url.startAccessingSecurityScopedResource()
                defer { if zugriff { url.stopAccessingSecurityScopedResource() } }
                let n = try sammlung.wiederherstellen(try Data(contentsOf: url))
                importMeldung = n == 0 ? "Alles aus der Sicherung war schon da." : "\(n) Platten übernommen."
            } catch {
                importMeldung = "Die Datei ist keine lesbare Sicherung."
            }
        }
    }

    private func anmelden() async {
        prueft = true; fehler = nil
        defer { prueft = false }
        do { try await zugang.anmelden(eingabe); eingabe = "" } catch { fehler = error.localizedDescription }
    }
}

/// Erstellt die Datei erst beim Antippen und öffnet dann das Teilen-Menü.
private struct Teilen: View {
    var titel: String
    var symbol: String
    var datei: () -> URL?
    @State private var bereit: Paket?

    struct Paket: Identifiable { let id = UUID(); let url: URL }

    var body: some View {
        Button { bereit = datei().map { Paket(url: $0) } } label: { Label(titel, systemImage: symbol) }
            .sheet(item: $bereit) { paket in
                VStack(spacing: 16) {
                    Text(paket.url.lastPathComponent).font(.headline)
                    ShareLink(item: paket.url) { Label("Sichern oder senden", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.borderedProminent)
                }
                .padding(24)
                .presentationDetents([.height(180)])
            }
    }
}
