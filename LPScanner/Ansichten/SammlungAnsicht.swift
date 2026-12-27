import SwiftUI

struct SammlungAnsicht: View {
    var zumScanner: () -> Void

    @EnvironmentObject private var sammlung: Sammlung
    @EnvironmentObject private var zugang: Zugang
    @AppStorage("gelbAb") private var gelbAb = Preisgrenzen.gelbStandard
    @AppStorage("wertvollAb") private var rotAb = Preisgrenzen.rotStandard
    @AppStorage("violettAb") private var violettAb = Preisgrenzen.violettStandard
    @AppStorage("sortierung") private var sortierung = Sortierung.neu
    @State private var suche = ""
    @State private var gewaehlt: Platte?
    @State private var aktualisiert: String?
    @State private var laeuft = false

    enum Sortierung: String, CaseIterable, Identifiable {
        case neu = "Zuletzt hinzugefügt", wert = "Wert", name = "Künstler"
        var id: String { rawValue }
    }

    private var sichtbar: [Platte] {
        let f = Textabgleich.falten(suche)
        let liste = f.isEmpty ? sammlung.platten : sammlung.platten.filter {
            Textabgleich.falten("\($0.pressung.name) \($0.pressung.merkmale)").contains(f)
        }
        switch sortierung {
        case .neu: return liste.sorted { $0.hinzugefuegt > $1.hinzugefuegt }
        case .wert: return liste.sorted { ($0.wert ?? -1) > ($1.wert ?? -1) }
        case .name: return liste.map { ($0, Textabgleich.falten($0.pressung.name)) }.sorted { $0.1 < $1.1 }.map(\.0)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if sammlung.platten.isEmpty { leer } else { liste }
            }
            .navigationTitle("Sammlung")
            .task { await preiseAktualisieren(nurAlte: true) }
            .onChange(of: sammlung.platten.count) { _, _ in Task { await preiseAktualisieren(nurAlte: true) } }
            .sheet(item: $gewaehlt) { PlatteAnsicht(platte: $0) }
            .alert("Problem mit der Sammlung", isPresented: Binding(
                get: { sammlung.speicherfehler != nil }, set: { if !$0 { sammlung.speicherfehler = nil } })) {
                Button("OK") {}
            } message: { Text(sammlung.speicherfehler ?? "") }
        }
    }

    private var leer: some View {
        ContentUnavailableView {
            Label("Noch keine Platten", systemImage: "opticaldisc")
        } description: {
            Text("Scanne ein Cover und tippe auf „Sammeln“. Hier siehst du dann, was alles zusammen wert ist.")
        } actions: {
            Button("Zum Scanner", action: zumScanner).buttonStyle(.borderedProminent).grosserKnopf()
        }
    }

    private var liste: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                uebersicht
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                    ForEach(sichtbar) { p in
                        Button { gewaehlt = p } label: { kachel(p) }.buttonStyle(.plain)
                    }
                }
                if sichtbar.isEmpty { Text("Nichts gefunden für „\(suche)“.").foregroundStyle(.secondary) }
            }
            .padding(16)
        }
        .searchable(text: $suche, prompt: "Künstler, Titel, Label")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Sortieren", selection: $sortierung) {
                        ForEach(Sortierung.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Button { Task { await preiseAktualisieren() } } label: { Label("Preise aktualisieren", systemImage: "arrow.clockwise") }
                        .disabled(laeuft)
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Sortieren und aktualisieren")
            }
        }
    }

    private var uebersicht: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Geld.text(sammlung.gesamtwert)).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
            Text(sammlung.platten.count == 1 ? "Richtwert für 1 Platte" : "Richtwert für \(sammlung.platten.filter { $0.verkauftFuer == nil }.count) Platten")
                .font(.subheadline).foregroundStyle(.secondary)
            if sammlung.ohnePreis > 0 {
                Text("\(sammlung.ohnePreis) ohne Preis nicht mitgezählt").font(.caption).foregroundStyle(.secondary)
            }
            if let aktualisiert { Text(aktualisiert).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func kachel(_ p: Platte) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Coverbild(adresse: p.pressung.bildGross, name: p.pressung.name, rundung: 12)
                .overlay(alignment: .bottomTrailing) {
                    if p.verkauftFuer != nil {
                        Text("Verkauft").font(.footnote.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.black.opacity(0.7), in: Capsule()).padding(8)
                    } else if let w = p.wert {
                        Etikett(text: Geld.kurz(w, p.preis?.waehrung ?? "EUR"), stufe: Preisgrenzen(gelb: gelbAb, rot: rotAb, violett: violettAb).stufe(w), groesse: 15).padding(8)
                    }
                }
            Text(p.pressung.titel).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(p.pressung.kuenstler).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(Rectangle())
    }

    /// Von selbst werden nur fehlende und über sechs Stunden alte Preise geholt.
    private func preiseAktualisieren(nurAlte: Bool = false) async {
        guard let db = zugang.datenbank else {
            if !nurAlte { aktualisiert = DiscogsFehler.keinToken.errorDescription }
            return
        }
        guard !laeuft else { return }
        laeuft = true
        defer { laeuft = false }
        var erledigt = Set<UUID>()
        // Jedes Mal neu nachsehen: Währenddessen können Platten dazukommen.
        while let platte = sammlung.platten.first(where: { !erledigt.contains($0.id) && brauchtPreis($0, nurAlte: nurAlte) }) {
            erledigt.insert(platte.id)
            aktualisiert = "Preise werden geladen (\(erledigt.count))"
            do {
                let info = try await db.preis(platte.pressung.id, mitVorschlaegen: true, nebenbei: true)
                // Neu holen, falls die Platte inzwischen geändert wurde.
                if var jetzt = sammlung.platte(platte.id), jetzt.pressung.id == platte.pressung.id {
                    jetzt.preis = info
                    sammlung.sichern(jetzt)
                }
            } catch {
                aktualisiert = Task.isCancelled ? nil : error.localizedDescription
                return
            }
        }
        aktualisiert = nurAlte ? nil : "Alle Preise sind aktuell"
    }

    private func brauchtPreis(_ p: Platte, nurAlte: Bool) -> Bool {
        guard p.verkauftFuer == nil else { return false }
        guard nurAlte, let stand = p.preis?.stand else { return true }
        return Date().timeIntervalSince(stand) >= Discogs.haltbarkeit
    }
}
