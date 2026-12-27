import SwiftUI
import UIKit

/// Bereitet ein Inserat für die gewählte Plattform vor.
struct VerkaufAnsicht: View {
    @Binding var platte: Platte
    var gespeichert: Bool

    @EnvironmentObject private var zugang: Zugang
    @EnvironmentObject private var sammlung: Sammlung
    @Environment(\.dismiss) private var schliessen
    @Environment(\.openURL) private var oeffne
    @AppStorage("plattform") private var plattform = Plattform.ebay
    @AppStorage("privatverkauf") private var privatverkauf = true
    @AppStorage("trackliste") private var trackliste = true
    @State private var titelliste: [String] = []
    @State private var titel = ""
    @State private var beschreibung = ""
    @State private var preis: Double?
    @State private var fotos: [Foto] = []
    /// Zuletzt automatisch geschriebener Text. Weicht das Feld davon ab, hat man selbst etwas geändert.
    @State private var vorlage: Inserat?
    @State private var studioOffen = false
    @Environment(\.scenePhase) private var phase
    @State private var schritt: Einstellschritt?
    /// Schritt beim Verlassen der App. Hat ihn der Kurzbefehl inzwischen geändert, zählt der neue.
    @State private var schrittBeimGehen: Einstellschritt?
    private let ablauf = Einstellablauf()
    /// Was gerade in der Zwischenablage liegt.
    @State private var kopiert: Einstellschritt?

    /// Nur ein kleines Vorschaubild. Das große Foto liegt in der Mediathek.
    struct Foto: Identifiable { let id = UUID(); let vorschau: UIImage }

    var body: some View {
        NavigationStack {
            Form {
                Section("Wo verkaufen?") {
                    Picker("Plattform", selection: $plattform) {
                        ForEach(Plattform.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if schritt != nil { assistent }
                fotobereich
                Section {
                    TextField("Titel", text: $titel, axis: .vertical)
                } header: { ueberschrift(.titel, "Titel für \(plattform.name)", titel) } footer: {
                    Text("\(titel.count) von \(plattform.titelLimit) Zeichen")
                        .foregroundStyle(titel.count > plattform.titelLimit ? Color.red : Color.secondary)
                }
                Section {
                    Geldfeld(titel: "Dein Preis", wert: $preis)
                    if let b = platte.bezahlt, let preis {
                        LabeledContent("Gewinn vor Versand und Gebühren", value: Geld.text(preis - b))
                    }
                } header: { ueberschrift(.preis, "Preis", Geld.eingabe(preis)) }
                Section {
                    TextEditor(text: $beschreibung).frame(minHeight: 200).font(.callout)
                    Toggle("Titelliste", isOn: $trackliste)
                    Toggle("Hinweis „Privatverkauf“", isOn: $privatverkauf)
                } header: { ueberschrift(.beschreibung, "Beschreibung", beschreibung) }
                Section {
                    Button { losgehts() } label: {
                        Text("\(plattform.name) öffnen").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).grosserKnopf()
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                } footer: {
                    Text("Der Titel ist dann schon kopiert. Jedes Mal, wenn du hierher zurückkommst, kopiert die App den nächsten Text: erst die Beschreibung, dann den Preis.")
                }
            }
            .navigationTitle("Verkaufen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { schliessen() } } }
            .modifier(TastaturFertig())
            .onAppear { if preis == nil { preis = platte.wert }; if vorlage == nil { neuSchreiben() } }
            .onChange(of: platte.preis) { _, _ in if preis == nil { preis = platte.wert } }
            .onChange(of: plattform) { _, _ in schritt = nil; neuSchreiben() }
            .onChange(of: titel) { _, _ in if kopiert == .titel { kopiert = nil } }
            .onChange(of: beschreibung) { _, _ in if kopiert == .beschreibung { kopiert = nil } }
            .onChange(of: preis) { _, _ in if kopiert == .preis { kopiert = nil } }
            .onChange(of: phase) { _, neu in phaseGewechselt(neu) }
            .onChange(of: trackliste) { _, _ in neuSchreiben(beschreibungErsetzen: true) }
            .onChange(of: privatverkauf) { _, _ in neuSchreiben(beschreibungErsetzen: true) }
            .task { await titellisteLaden() }
            .fullScreenCover(isPresented: $studioOffen) {
                FotostudioAnsicht { neue in fotos += neue.map { Foto(vorschau: $0) } }
            }
        }
    }

    private var assistent: some View {
        Section {
            ForEach(Einstellschritt.allCases) { s in
                Button { kopiere(s) } label: {
                    HStack {
                        Image(systemName: s.rawValue < (schritt?.rawValue ?? 0) ? "checkmark.circle.fill" : (s == schritt ? "doc.on.clipboard.fill" : "circle"))
                            .foregroundStyle(Farbe.akzent).frame(width: 26)
                        Text(s.name).foregroundStyle(.primary).fontWeight(s == schritt ? .bold : .regular)
                        Spacer()
                        if s == schritt { Text("kopiert, jetzt einfügen").font(.caption).foregroundStyle(.secondary) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            NavigationLink { SchnellEinfuegenAnsicht() } label: {
                Label("Schneller: auf die Rückseite tippen", systemImage: "hand.tap")
            }
        } header: { Text("Einstellen bei \(plattform.name)") } footer: {
            Text("Wechsle über den App-Umschalter zurück, dann bleibt dein angefangenes Inserat offen.")
        }
    }

    private func kopiere(_ s: Einstellschritt) {
        // Immer den neuesten Stand übernehmen, falls Text oder Preis noch geändert wurden.
        ablauf.starten(titel: titel, beschreibung: beschreibung, preis: Geld.eingabe(preis))
        UIPasteboard.general.string = ablauf.text(s) ?? ""
        schritt = s
        kopiert = s
    }

    /// Kommt man von der Verkaufs-App zurück, ist der nächste Text dran.
    private func phaseGewechselt(_ neu: ScenePhase) {
        if neu == .background { schrittBeimGehen = schritt }
        guard neu == .active, let vorher = schrittBeimGehen else { return }
        schrittBeimGehen = nil
        if let jetzt = ablauf.schritt, jetzt != vorher {
            schritt = jetzt
        } else if let n = vorher.naechster {
            kopiere(n)
        }
    }

    private var fotobereich: some View {
        Section {
            if !fotos.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(fotos) { f in
                            Image(uiImage: f.vorschau).resizable().scaledToFill().frame(width: 96, height: 96).clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
            Button { studioOffen = true } label: { Label(fotos.isEmpty ? "Verkaufsfotos scannen" : "Weitere Fotos scannen", systemImage: "camera.viewfinder") }
        } header: { Text("Fotos") } footer: {
            if fotos.isEmpty {
                Text("Scanne Vorderseite, Rückseite und Platte. Die App zieht sie gerade, legt sie auf einen Hintergrund deiner Wahl und sichert sie in deiner Mediathek.")
            } else {
                Text(fotos.count == 1 ? "1 Foto liegt in deiner Mediathek." : "\(fotos.count) Fotos liegen in deiner Mediathek.")
            }
        }
    }

    /// Überschrift mit Kopieren-Knopf direkt daneben.
    private func ueberschrift(_ feld: Einstellschritt, _ name: String, _ text: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Button { nurKopieren(feld, text) } label: {
                Label(kopiert == feld ? "Kopiert" : "Kopieren", systemImage: kopiert == feld ? "checkmark" : "doc.on.doc")
                    .font(.subheadline.weight(.semibold))
                    .padding(.vertical, 6).padding(.leading, 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(text.isEmpty ? Color.secondary : (kopiert == feld ? Color.green : Farbe.akzent))
            .disabled(text.isEmpty)
            .accessibilityLabel(kopiert == feld ? "\(name) kopiert" : "\(name) kopieren")
        }
        .textCase(nil)
    }

    /// Läuft der Assistent schon, springt er mit. Sonst wird nur kopiert.
    private func nurKopieren(_ feld: Einstellschritt, _ text: String) {
        if schritt != nil { kopiere(feld); return }
        UIPasteboard.general.string = text
        kopiert = feld
    }

    /// Schreibt Titel und Beschreibung neu, lässt aber stehen, was man selbst geändert hat.
    private func neuSchreiben(beschreibungErsetzen: Bool = false) {
        let neu = Inserat.erstelle(platte, plattform: plattform, titelliste: titelliste,
                                   optionen: .init(privatverkauf: privatverkauf, trackliste: trackliste))
        if vorlage == nil || titel == vorlage?.titel { titel = neu.titel }
        if vorlage == nil || beschreibungErsetzen || beschreibung == vorlage?.beschreibung { beschreibung = neu.beschreibung }
        vorlage = neu
    }

    private func titellisteLaden() async {
        guard titelliste.isEmpty, let db = zugang.datenbank, let d = try? await db.details(platte.pressung.id) else { return }
        titelliste = d.titelliste
        neuSchreiben()
    }

    private func losgehts() {
        kopiere(.titel)
        if !platte.gelistet.contains(plattform) { platte.gelistet.append(plattform) }
        if gespeichert { sammlung.sichern(platte) }
        oeffne(plattform.adresse)
    }
}
