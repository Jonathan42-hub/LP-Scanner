import SwiftUI

/// Preis, Pressung und Gewinn einer Platte. Für neue Funde und für Einträge der Sammlung.
struct PlatteAnsicht: View {
    @EnvironmentObject private var zugang: Zugang
    @EnvironmentObject private var sammlung: Sammlung
    @Environment(\.dismiss) private var schliessen
    @AppStorage("gelbAb") private var gelbAb = Preisgrenzen.gelbStandard
    @AppStorage("wertvollAb") private var rotAb = Preisgrenzen.rotStandard
    @AppStorage("violettAb") private var violettAb = Preisgrenzen.violettStandard
    @State private var platte: Platte
    @State private var auswahl: [Pressung]
    private let sicherheit: Treffer.Sicherheit
    private let warGespeichert: Bool
    private let falschErkannt: (() -> Void)?
    @State private var laedt = false
    @State private var fehler: String?
    @State private var verkaufOffen = false
    @State private var pressungenOffen = false
    @State private var loeschfrage = false

    init(treffer: Treffer, falschErkannt: (() -> Void)? = nil) {
        self.falschErkannt = falschErkannt
        _platte = State(initialValue: Platte(pressung: treffer.pressung))
        _auswahl = State(initialValue: treffer.auswahl)
        sicherheit = treffer.sicherheit
        warGespeichert = false
    }

    init(platte: Platte) {
        falschErkannt = nil
        _platte = State(initialValue: platte)
        _auswahl = State(initialValue: [platte.pressung])
        sicherheit = .pressung
        warGespeichert = true
    }

    var body: some View {
        NavigationStack {
            Form {
                kopf
                preisbereich
                pressungsbereich
                Section("Zustand") {
                    Zustandswahl(titel: "Platte", zustand: $platte.zustandPlatte)
                    Zustandswahl(titel: "Hülle", zustand: $platte.zustandHuelle)
                }
                rechnung
                Section("Notiz") {
                    TextField("z. B. Knick an der Ecke, Poster dabei", text: $platte.notiz, axis: .vertical).lineLimit(1...5)
                }
                aktionen
            }
            .navigationTitle(warGespeichert ? "Platte" : "Fund")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(warGespeichert ? "Fertig" : "Schließen") {
                        schliessen()
                    }
                }
            }
            .modifier(TastaturFertig())
            .task(id: platte.pressung.id) { await preisLaden() }
            .sheet(isPresented: $verkaufOffen) { VerkaufAnsicht(platte: $platte, gespeichert: istGespeichert) }
            .sheet(isPresented: $pressungenOffen) { Pressungswahl(auswahl: $auswahl, gewaehlt: Binding(get: { platte.pressung }, set: { neu in
                    // Der alte Preis gehört zur alten Pressung.
                    if neu.id != platte.pressung.id { platte.preis = nil }
                    platte.pressung = neu
                })) }
            .confirmationDialog("Platte aus der Sammlung löschen?", isPresented: $loeschfrage, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) { sammlung.entfernen(platte.id); schliessen() }
            }
        }
        // Sobald die Platte in der Sammlung ist, wird jede Änderung gleich übernommen.
        .onChange(of: platte) { _, neu in if sammlung.platte(neu.id) != nil { sammlung.sichern(neu) } }
    }

    private var istGespeichert: Bool { sammlung.platte(platte.id) != nil }

    private var kopf: some View {
        Section {
            VStack(spacing: 14) {
                Coverbild(adresse: platte.pressung.bildGross, name: platte.pressung.name, rundung: 12)
                    .frame(width: 220, height: 220)
                    .shadow(color: .black.opacity(0.25), radius: 18, y: 10)
                VStack(spacing: 3) {
                    Text(platte.pressung.titel).font(.title2.bold())
                    Text(platte.pressung.kuenstler).font(.title3).foregroundStyle(Farbe.akzent)
                    Text(platte.pressung.merkmale).font(.footnote).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    if !istGespeichert {
                        Button { sammlung.sichern(platte) } label: {
                            Label(sammlung.enthaelt(platte.pressung) ? "Noch eine" : "Sammeln", systemImage: "plus").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered).grosserKnopf()
                    } else {
                        Label("Gesammelt", systemImage: "checkmark").fontWeight(.semibold)
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                    Button { verkaufOffen = true } label: {
                        Label("Verkaufen", systemImage: "tag").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).grosserKnopf()
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        }
    }

    @ViewBuilder private var preisbereich: some View {
        Section {
            if let wert = platte.wert, let info = platte.preis {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(info.vorschlag(platte.zustandPlatte) == nil ? "Günstigstes Angebot" : "Preisvorschlag für \(platte.zustandPlatte.kuerzel)")
                            .font(.subheadline.weight(.semibold))
                        Text(info.angebote == 1 ? "1 Angebot auf Discogs" : "\(info.angebote) Angebote auf Discogs")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Etikett(text: Geld.text(wert, info.waehrung), stufe: Preisgrenzen(gelb: gelbAb, rot: rotAb, violett: violettAb).stufe(wert), groesse: 22)
                }
                .padding(.vertical, 4)
                if info.vorschlag(platte.zustandPlatte) != nil, let g = info.guenstigstes {
                    LabeledContent("Günstigstes Angebot", value: Geld.text(g, info.waehrung))
                }
            } else if laedt {
                HStack { ProgressView(); Text("Preis wird geladen").foregroundStyle(.secondary) }
            } else if let fehler {
                Text(fehler).foregroundStyle(.secondary)
                Button("Noch einmal versuchen") { Task { await preisLaden() } }
            } else {
                Text("Gerade bietet niemand diese Pressung auf Discogs an. Schau dir andere Pressungen an.").foregroundStyle(.secondary)
            }
            if let seite = platte.pressung.discogsSeite {
                Link("Auf Discogs ansehen", destination: seite)
            }
        } footer: {
            if let info = platte.preis, info.vorschlaege.isEmpty, info.guenstigstes != nil {
                Text("Das ist ein Angebotspreis in beliebigem Zustand, kein Verkaufspreis. Preise je Zustand bekommst du, wenn du bei Discogs die Verkäufer-Einstellungen ausfüllst.")
            }
        }
    }

    private var pressungsbereich: some View {
        Section {
            Button { pressungenOffen = true } label: {
                HStack {
                    Text("Pressung").foregroundStyle(.primary)
                    Spacer()
                    Text(platte.pressung.katalognummer.isEmpty ? platte.pressung.jahr : platte.pressung.katalognummer)
                        .foregroundStyle(.secondary).lineLimit(1)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } footer: {
            if sicherheit == .vermutung {
                Text("Nur vermutet: Lesbar war der Künstler, das Album hat die App nach dem Coverbild gewählt. Prüfe, ob es stimmt.")
            } else if sicherheit == .album, auswahl.count > 1 {
                Text("Vom Cover allein ist nur das Album sicher. Vergleiche die Katalognummer auf dem Rücken, der Wert kann je Pressung stark abweichen.")
            }
        }
    }

    private var rechnung: some View {
        Section("Rechnung") {
            Geldfeld(titel: "Bezahlt", wert: $platte.bezahlt)
            if istGespeichert { Geldfeld(titel: "Verkauft für", wert: $platte.verkauftFuer) }
            if let g = platte.gewinn {
                LabeledContent(platte.verkauftFuer == nil ? "Möglicher Gewinn" : "Gewinn") {
                    Text(Geld.text(g)).bold().monospacedDigit().foregroundStyle(g >= 0 ? Color.green : Color.red)
                }
            }
        }
    }

    @ViewBuilder private var aktionen: some View {
        if !platte.gelistet.isEmpty {
            Section { LabeledContent("Inserat vorbereitet", value: platte.gelistet.map(\.name).joined(separator: ", ")) }
        }
        if let falschErkannt, !istGespeichert {
            Section {
                Button("Falsch erkannt", role: .destructive) { falschErkannt(); schliessen() }.frame(maxWidth: .infinity)
            } footer: {
                Text("Die App sucht dann an derselben Stelle nach dem nächstbesten Treffer.")
            }
        }
        if warGespeichert {
            Section {
                Button("Aus der Sammlung löschen", role: .destructive) { loeschfrage = true }.frame(maxWidth: .infinity)
            }
        }
    }

    private func preisLaden() async {
        guard let db = zugang.datenbank else { fehler = DiscogsFehler.keinToken.errorDescription; return }
        let id = platte.pressung.id
        laedt = true; fehler = nil
        do {
            let info = try await db.preis(id, mitVorschlaegen: true)
            // Inzwischen könnte eine andere Pressung gewählt sein.
            guard platte.pressung.id == id else { return }
            platte.preis = info
        } catch {
            guard !Task.isCancelled else { return }
            fehler = error.localizedDescription
        }
        laedt = false
    }
}

/// Liste aller Pressungen desselben Albums.
struct Pressungswahl: View {
    @Binding var auswahl: [Pressung]
    @Binding var gewaehlt: Pressung
    @EnvironmentObject private var zugang: Zugang
    @Environment(\.dismiss) private var schliessen
    @State private var filter = ""
    @State private var fehler: String?
    @State private var laedt = false

    private var sichtbar: [Pressung] {
        let w = Textabgleich.falten(filter).split(separator: " ")
        guard !w.isEmpty else { return auswahl }
        return auswahl.filter { p in
            let alles = Textabgleich.falten("\(p.merkmale) \(p.format) \(p.barcodes.joined(separator: " "))")
            return w.allSatisfy { alles.contains($0) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if laedt { HStack { ProgressView(); Text("Weitere Pressungen werden geladen").foregroundStyle(.secondary) } }
                if let fehler { Text(fehler).foregroundStyle(.secondary) }
                if sichtbar.isEmpty && !laedt { Text("Keine Pressung passt zu „\(filter)“.").foregroundStyle(.secondary) }
                ForEach(sichtbar) { p in
                    Button { gewaehlt = p; schliessen() } label: {
                        Pressungszeile(pressung: p, gewaehlt: p.id == gewaehlt.id)
                    }
                    .buttonStyle(.plain)
                }
            }
            .searchable(text: $filter, prompt: "Katalognummer, Jahr oder Land")
            .navigationTitle("Pressung wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { schliessen() } } }
            .task { await mehrLaden() }
        }
    }

    private func mehrLaden() async {
        guard let db = zugang.datenbank else { return }
        laedt = true
        defer { laedt = false }
        do {
            let alle = try await db.suche(text: "\(gewaehlt.kuenstler) \(gewaehlt.titel)")
            let da = Set(auswahl.map(\.id))
            auswahl += alle.filter { !da.contains($0.id) && $0.gleichesAlbum(wie: gewaehlt) }
        } catch { if !Task.isCancelled { fehler = error.localizedDescription } }
    }
}
