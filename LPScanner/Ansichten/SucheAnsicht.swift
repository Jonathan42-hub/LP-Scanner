import SwiftUI

/// Suche von Hand, wenn das Cover keinen lesbaren Text hat.
struct SucheAnsicht: View {
    @EnvironmentObject private var zugang: Zugang
    @Environment(\.dismiss) private var schliessen
    @State private var text = ""
    @State private var art = 0
    @State private var ergebnisse: [Pressung] = []
    @State private var laedt = false
    @State private var meldung: String?
    @State private var gewaehlt: Fundstueck?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Suchen nach", selection: $art) {
                        Text("Titel").tag(0)
                        Text("Katalognr.").tag(1)
                        Text("Barcode").tag(2)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        TextField(["Künstler und Titel", "z. B. SHVL 804", "Zahlen unter dem Strichcode"][art], text: $text)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { Task { await suchen() } }
                        if laedt { ProgressView() }
                    }
                    Button("Suchen") { Task { await suchen() } }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || laedt)
                } footer: {
                    Text("Die Katalognummer steht auf dem Rücken der Hülle und auf dem Label in der Mitte der Platte.")
                }
                if let meldung { Text(meldung).foregroundStyle(.secondary) }
                ForEach(ergebnisse) { p in
                    Button { waehle(p) } label: { Pressungszeile(pressung: p) }.buttonStyle(.plain)
                }
            }
            .navigationTitle("Platte suchen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { schliessen() } } }
            .sheet(item: $gewaehlt) { PlatteAnsicht(treffer: $0.treffer) }
        }
    }

    private func suchen() async {
        guard let db = zugang.datenbank else { meldung = DiscogsFehler.keinToken.errorDescription; return }
        let frage = text.trimmingCharacters(in: .whitespaces)
        guard !frage.isEmpty, !laedt else { return }
        laedt = true; meldung = nil
        defer { laedt = false }
        do {
            switch art {
            case 1: ergebnisse = try await db.suche(katalognummer: frage)
            case 2: ergebnisse = try await db.suche(barcode: frage)
            default: ergebnisse = try await db.suche(text: frage)
            }
            if ergebnisse.isEmpty { meldung = "Nichts gefunden. Versuche es mit weniger Wörtern." }
        } catch { meldung = error.localizedDescription }
    }

    private func waehle(_ p: Pressung) {
        let auswahl = [p] + ergebnisse.filter { $0.id != p.id && $0.gleichesAlbum(wie: p) }
        gewaehlt = Fundstueck(id: UUID(), treffer: Treffer(
            pressung: p, auswahl: auswahl, sicherheit: .pressung, von: nil, bis: nil, waehrung: "EUR"))
    }
}

struct Pressungszeile: View {
    var pressung: Pressung
    var gewaehlt = false

    var body: some View {
        HStack(spacing: 12) {
            Coverbild(adresse: pressung.bildKlein, name: pressung.name).frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(pressung.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(pressung.merkmale).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if !pressung.format.isEmpty {
                    Text(pressung.format).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if gewaehlt { Image(systemName: "checkmark").foregroundStyle(Farbe.akzent).accessibilityLabel("Ausgewählt") }
        }
        .contentShape(Rectangle())
    }
}
