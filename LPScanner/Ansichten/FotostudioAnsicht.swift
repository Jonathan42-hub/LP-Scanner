import PhotosUI
import SwiftUI
import UIKit

struct Aufnahme: Identifiable {
    let id = UUID()
    var art: Aufnahmeart
    var original: UIImage
    var ecken = Ecken.standard
    /// Freigestelltes Cover oder freigestellte Platte. `nil`, solange gerechnet wird.
    var motiv: UIImage?
    var vorschau: UIImage?
    /// Zählt hoch, wenn neu freigestellt wurde.
    var fassung = 0
    /// Wofür die Vorschau gerechnet wurde. Stimmt das noch, muss nichts neu gerechnet werden.
    var vorschauFuer = ""
    /// In dieser Fassung liegt das Foto schon in der Mediathek.
    var gesichertFuer: String?
    var hinweis: String?
}

@MainActor
final class FotostudioModell: ObservableObject {
    @Published var aufnahmen: [Aufnahme] = []
    @Published var gewaehlt: UUID?
    @Published private(set) var sichert = false
    @Published var fehler: String?
    private(set) var hintergrund = Hintergrund.weiss
    private(set) var format = Fotoformat.quadrat
    private var runde = 0
    static let hoechstens = 12

    var aktuelle: Aufnahme? { aufnahmen.first { $0.id == gewaehlt } }
    private var rechnet: Bool { aufnahmen.contains { $0.motiv == nil } }
    var fertig: Bool { !aufnahmen.isEmpty && !rechnet && !sichert }

    func dazu(_ bild: UIImage, _ art: Aufnahmeart, ecken bekannt: Ecken? = nil) {
        guard aufnahmen.count < Self.hoechstens else { fehler = "Mehr als \(Self.hoechstens) Fotos auf einmal gehen nicht."; return }
        let neu = Aufnahme(art: art, original: bild)
        aufnahmen.append(neu)
        gewaehlt = neu.id
        Task {
            let (gerade, ecken) = await Task.detached(priority: .userInitiated) { () -> (UIImage, Ecken?) in
                let gerade = Fotostudio.aufrecht(bild)
                // Als JPEG gehalten braucht ein Foto nur einen Bruchteil des Arbeitsspeichers.
                let sparsam = gerade.jpegData(compressionQuality: 0.95).flatMap { UIImage(data: $0) } ?? gerade
                return (sparsam, bekannt ?? (art.hatEcken ? Fotostudio.ecken(in: gerade) : nil))
            }.value
            aendern(neu.id) {
                $0.original = gerade
                $0.ecken = ecken ?? .standard
                if art.hatEcken, ecken == nil { $0.hinweis = "Kanten nicht gefunden. Tippe auf „Ecken“ und zieh sie zurecht." }
            }
            await freistellen(neu.id)
        }
    }

    private func aendern(_ id: UUID, _ wie: (inout Aufnahme) -> Void) {
        if let i = aufnahmen.firstIndex(where: { $0.id == id }) { wie(&aufnahmen[i]) }
    }

    func neueEcken(_ id: UUID, _ ecken: Ecken) {
        aendern(id) { $0.ecken = ecken; $0.hinweis = nil }
        Task { await freistellen(id) }
    }

    func neueArt(_ id: UUID, _ art: Aufnahmeart) {
        aendern(id) { $0.art = art; $0.hinweis = nil }
        Task { await freistellen(id) }
    }

    private func freistellen(_ id: UUID) async {
        guard let a = aufnahmen.first(where: { $0.id == id }) else { return }
        let motiv = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            switch a.art {
            case .vorderseite, .rueckseite: return Fotostudio.entzerren(a.original, a.ecken)
            case .platte: return Fotostudio.motiv(in: a.original)
            case .schaden: return a.original
            }
        }.value
        aendern(id) {
            // Inzwischen wieder geändert? Dann kommt gleich ein neueres Ergebnis.
            guard $0.art == a.art, $0.ecken == a.ecken else { return }
            $0.motiv = motiv ?? a.original
            $0.fassung += 1
            if motiv == nil { $0.hinweis = "Ließ sich nicht freistellen. Nimm einen einfarbigen Untergrund." }
        }
        await vorschauen()
    }

    func gestalten(_ hintergrund: Hintergrund, _ format: Fotoformat) {
        self.hintergrund = hintergrund
        self.format = format
        Task { await vorschauen() }
    }

    /// Rechnet die Vorschauen neu, das gerade sichtbare Foto zuerst.
    private func vorschauen() async {
        runde += 1
        let meine = runde
        for a in aufnahmen.sorted(by: { ($0.id == gewaehlt ? 0 : 1) < ($1.id == gewaehlt ? 0 : 1) }) {
            // Wurde schon weitergetippt? Dann lohnt sich dieser Hintergrund nicht mehr.
            guard meine == runde else { return }
            let fuer = schluessel(a)
            guard a.vorschau == nil || a.vorschauFuer != fuer, let bild = await bild(a, breite: 900) else { continue }
            guard meine == runde else { return }
            aendern(a.id) {
                $0.vorschau = bild
                $0.vorschauFuer = fuer
            }
        }
    }

    private var farbquelle: Aufnahme? { aufnahmen.first { $0.art == .vorderseite && $0.motiv != nil } }

    private func schluessel(_ a: Aufnahme) -> String {
        if a.art == .schaden { return "schaden-\(a.fassung)" }
        // Nur bei Coverfarben hängt das Ergebnis auch vom vorderen Cover ab.
        let quelle = hintergrund == .passend ? farbquelle.map { "\($0.id)-\($0.fassung)" } ?? "" : ""
        return "\(hintergrund.rawValue)-\(format.rawValue)-\(a.fassung)-\(quelle)"
    }

    private func bild(_ a: Aufnahme, breite: CGFloat) async -> UIImage? {
        guard let motiv = a.motiv else { return nil }
        // Schäden und nicht freigestellte Fotos bleiben, wie sie sind.
        if a.art == .schaden || (a.art == .platte && (motiv === a.original || hintergrund == .ohne)) { return a.original }
        let quelle = farbquelle?.motiv ?? motiv
        let (h, f) = (hintergrund, format)
        return await Task.detached(priority: .userInitiated) {
            Fotostudio.montieren(motiv, auf: h, format: f, breite: breite, farbquelle: quelle)
        }.value
    }

    func loeschen(_ id: UUID) {
        aufnahmen.removeAll { $0.id == id }
        if gewaehlt == id { gewaehlt = aufnahmen.last?.id }
    }

    /// Rechnet alles in voller Größe und legt es in der Mediathek ab. Liefert kleine Vorschaubilder.
    func sichern() async -> [UIImage]? {
        guard fertig else { return nil }
        sichert = true
        fehler = nil
        defer { sichert = false }
        do {
            // Einzeln, damit nie mehrere große Bilder zugleich im Speicher liegen.
            for a in aufnahmen {
                // Nach einem Fehler beim zweiten Versuch nichts doppelt ablegen.
                let fuer = schluessel(a)
                guard a.gesichertFuer != fuer, let gross = await bild(a, breite: 2000) else { continue }
                try await Fotostudio.sichern([gross])
                aendern(a.id) { $0.gesichertFuer = fuer }
            }
            return aufnahmen.compactMap { $0.vorschau.map { Fotostudio.aufrecht($0, max: 300) } }
        } catch {
            fehler = error.localizedDescription
            return nil
        }
    }
}

/// Fotos scannen, geradeziehen und auf einen Hintergrund legen.
struct FotostudioAnsicht: View {
    var fertig: ([UIImage]) -> Void

    @Environment(\.dismiss) private var schliessen
    @AppStorage("fotoHintergrund") private var hintergrund = Hintergrund.weiss
    @AppStorage("fotoFormat") private var format = Fotoformat.quadrat
    @StateObject private var modell = FotostudioModell()
    @State private var scannerOffen = false
    @State private var eckenOffen = false
    @State private var importiert: [PhotosPickerItem] = []
    @State private var verwerfen = false
    @State private var begruesst = false

    var body: some View {
        NavigationStack {
            Group {
                if modell.aufnahmen.isEmpty { leer } else { studio }
            }
            .navigationTitle("Verkaufsfotos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { if modell.aufnahmen.isEmpty { schliessen() } else { verwerfen = true } }
                        .disabled(modell.sichert)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if modell.sichert { ProgressView() } else {
                        Button("Sichern") { Task { if let kleine = await modell.sichern() { fertig(kleine); schliessen() } } }
                            .disabled(!modell.fertig)
                    }
                }
            }
            .confirmationDialog("Fotos verwerfen?", isPresented: $verwerfen, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) { schliessen() }
            }
        }
        .onAppear {
            modell.gestalten(hintergrund, format)
            #if SWIFTBROWSER
            if modell.aufnahmen.isEmpty { Vorfuehrfotos.alle.forEach { modell.dazu($0.0, $0.1, ecken: $0.2) } }
            #else
            if !begruesst {
                begruesst = true
                // Erst das Studio fertig einblenden, dann den Scanner darüber. Beides zugleich verschluckt iOS manchmal.
                Task {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    if modell.aufnahmen.isEmpty { scannerOffen = true }
                }
            }
            #endif
        }
        .onChange(of: hintergrund) { _, _ in modell.gestalten(hintergrund, format) }
        .onChange(of: format) { _, _ in modell.gestalten(hintergrund, format) }
        .onChange(of: importiert) { _, neu in Task { await einlesen(neu) } }
        #if !SWIFTBROWSER
        .fullScreenCover(isPresented: $scannerOffen) {
            FotoscannerAnsicht(schon: modell.aufnahmen.map(\.art)) { modell.dazu($0, $1) }
        }
        #endif
        .sheet(isPresented: $eckenOffen) {
            if let a = modell.aktuelle { EckenAnsicht(bild: a.original, ecken: a.ecken) { modell.neueEcken(a.id, $0) } }
        }
    }

    private var leer: some View {
        ContentUnavailableView {
            Label("Noch keine Fotos", systemImage: "camera.viewfinder")
        } description: {
            Text("Scanne Vorderseite, Rückseite und Platte. Die App zieht sie gerade und legt sie auf einen schönen Hintergrund.")
        } actions: {
            Button("Scanner öffnen") { scannerOffen = true }.buttonStyle(.borderedProminent).grosserKnopf()
            mediathek { Text("Aus der Mediathek") }
        }
    }

    private func mediathek<L: View>(@ViewBuilder _ aussehen: () -> L) -> some View {
        PhotosPicker(selection: $importiert, maxSelectionCount: 8, matching: .images, label: aussehen)
    }

    private var studio: some View {
        VStack(spacing: 14) {
            grosseVorschau
            if let t = modell.fehler ?? modell.aktuelle?.hinweis {
                Text(t).font(.footnote).foregroundStyle(modell.fehler == nil ? Color.secondary : Color.red)
                    .multilineTextAlignment(.center).padding(.horizontal, 20)
            }
            werkzeuge
            filmstreifen
            Divider()
            hintergruende
            Picker("Format", selection: $format) {
                ForEach(Fotoformat.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented).padding(.horizontal, 20)
        }
        .padding(.vertical, 12)
    }

    private var grosseVorschau: some View {
        ZStack {
            Color(uiColor: .secondarySystemBackground)
            if let b = modell.aktuelle?.vorschau {
                Image(uiImage: b).resizable().scaledToFit()
                    .accessibilityLabel("Vorschau: \(modell.aktuelle?.art.name ?? "")")
            } else {
                ProgressView()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private var werkzeuge: some View {
        if let a = modell.aktuelle {
            HStack(spacing: 10) {
                Menu {
                    Picker("Motiv", selection: Binding(get: { a.art }, set: { modell.neueArt(a.id, $0) })) {
                        ForEach(Aufnahmeart.allCases) { Text($0.name).tag($0) }
                    }
                } label: { Label(a.art.name, systemImage: "chevron.up.chevron.down") }
                if a.art.hatEcken {
                    Button { eckenOffen = true } label: { Label("Ecken", systemImage: "crop") }
                }
                Button(role: .destructive) { modell.loeschen(a.id) } label: { Label("Löschen", systemImage: "trash") }
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).font(.subheadline.weight(.medium))
        }
    }

    private var filmstreifen: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(modell.aufnahmen) { a in
                    Button { modell.gewaehlt = a.id } label: {
                        ZStack {
                            Color(uiColor: .secondarySystemBackground)
                            if let v = a.vorschau { Image(uiImage: v).resizable().scaledToFill() } else { ProgressView() }
                        }
                        .frame(width: 58, height: 58)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(a.id == modell.gewaehlt ? Farbe.akzent : .clear, lineWidth: 3)
                        }
                    }
                    .buttonStyle(.plain).accessibilityLabel(a.art.name)
                }
                Button { scannerOffen = true } label: { zusatz("camera.viewfinder") }.buttonStyle(.plain).accessibilityLabel("Weiteres Foto scannen")
                mediathek { zusatz("photo.on.rectangle") }.accessibilityLabel("Foto aus der Mediathek")
            }
            .padding(.horizontal, 20)
        }
        .frame(height: 58)
    }

    private func zusatz(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.title3).foregroundStyle(Farbe.akzent).frame(width: 58, height: 58)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var hintergruende: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Hintergrund.allCases) { h in
                    Button { hintergrund = h } label: {
                        VStack(spacing: 5) {
                            muster(h).frame(width: 62, height: 62)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(h == hintergrund ? Farbe.akzent : Color.primary.opacity(0.12), lineWidth: h == hintergrund ? 3 : 1)
                                }
                            Text(h.name).font(.caption2.weight(h == hintergrund ? .semibold : .regular))
                                .foregroundStyle(h == hintergrund ? Color.primary : Color.secondary).lineLimit(1)
                        }
                        .frame(width: 70)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hintergrund \(h.name)")
                }
            }
            .padding(.horizontal, 20)
        }
        .frame(height: 84)
    }

    @ViewBuilder private func muster(_ h: Hintergrund) -> some View {
        if let datei = h.datei {
            // Kleine Fassung: Die großen Bilder bräuchten für die Auswahl über 100 MB Arbeitsspeicher.
            Image(datei + "_klein").resizable().scaledToFill()
        } else if h == .passend {
            LinearGradient(colors: [.orange, .pink, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Image(systemName: "nosign").font(.title2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(uiColor: .secondarySystemBackground))
        }
    }

    private func einlesen(_ neu: [PhotosPickerItem]) async {
        guard !neu.isEmpty else { return }
        importiert = []
        for item in neu {
            guard let daten = try? await item.loadTransferable(type: Data.self), let bild = UIImage(data: daten) else {
                modell.fehler = "Ein Foto ließ sich nicht laden."
                continue
            }
            modell.dazu(bild, Aufnahmeart.vorschlag(nach: modell.aufnahmen.map(\.art)))
        }
    }
}

extension Aufnahmeart {
    /// Was als Nächstes fehlt: erst vorne, dann hinten, dann die Platte.
    static func vorschlag(nach schon: [Aufnahmeart]) -> Aufnahmeart {
        [.vorderseite, .rueckseite, .platte].first { !schon.contains($0) } ?? .schaden
    }
}

/// Zieht die vier Ecken von Hand zurecht.
struct EckenAnsicht: View {
    var bild: UIImage
    @State var ecken: Ecken
    var fertig: (Ecken) -> Void
    @Environment(\.dismiss) private var schliessen
    @State private var beginn: Ecken?

    var body: some View {
        NavigationStack {
            GeometryReader { g in
                let r = Fotolage.mittig(bild.size, in: g.size, anteil: 0.92)
                ZStack {
                    Image(uiImage: bild).resizable().frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
                    umriss(ecken, in: r).fill(Farbe.akzent.opacity(0.18))
                    umriss(ecken, in: r).stroke(ecken.gueltig ? Farbe.akzent : .red, lineWidth: 2.5)
                    ForEach(0..<4, id: \.self) { i in griff(i, in: r) }
                }
                .frame(width: g.size.width, height: g.size.height)
                .coordinateSpace(name: "ecken")
            }
            .background(Color.black)
            .navigationTitle("Ecken anpassen")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { schliessen() } }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { fertig(ecken); schliessen() }.disabled(!ecken.gueltig) }
            }
        }
        // Sonst würde das Ziehen einer Ecke das Blatt schließen.
        .interactiveDismissDisabled()
        .preferredColorScheme(.dark)
    }

    private func griff(_ i: Int, in r: CGRect) -> some View {
        let p = ecken.alle[i]
        return Circle().fill(.white).frame(width: 26, height: 26)
            .overlay(Circle().stroke(Farbe.akzent, lineWidth: 3))
            .frame(width: 60, height: 60).contentShape(Circle())
            .position(x: r.minX + p.x * r.width, y: r.minY + p.y * r.height)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("ecken")).onChanged { w in
                let start = beginn ?? ecken
                beginn = start
                // Um die Strecke verschieben statt unter den Finger springen.
                var alle = ecken.alle
                alle[i] = CGPoint(x: min(1, max(0, start.alle[i].x + w.translation.width / r.width)),
                                  y: min(1, max(0, start.alle[i].y + w.translation.height / r.height)))
                ecken.alle = alle
            }.onEnded { _ in beginn = nil })
            .accessibilityLabel(["Ecke oben links", "Ecke oben rechts", "Ecke unten rechts", "Ecke unten links"][i])
    }
}

/// Viereck aus vier Ecken, eingepasst in einen Rahmen.
func umriss(_ e: Ecken, in r: CGRect) -> Path {
    Path { p in
        p.addLines(e.alle.map { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + $0.y * r.height) })
        p.closeSubpath()
    }
}
