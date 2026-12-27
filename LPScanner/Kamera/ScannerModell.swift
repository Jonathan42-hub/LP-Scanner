import SwiftUI

/// Eine Platte, die in dieser Scan-Runde gefunden wurde.
struct Fundstueck: Identifiable {
    let id: UUID
    var treffer: Treffer
}

/// Die Schilder im Kamerabild. Eigenes Objekt, damit 15 Änderungen pro Sekunde
/// nur diese Ebene neu zeichnen und nicht den ganzen Bildschirm.
@MainActor
final class Marken: ObservableObject {
    @Published fileprivate(set) var spuren: [Spur] = []
    @Published fileprivate(set) var seitenverhaeltnis = 9.0 / 16.0
}

/// Verbindet Kamera, Verfolger und Erkennung.
@MainActor
final class ScannerModell: ObservableObject {
    let marken = Marken()
    @Published private(set) var siehtNichts = true
    @Published private(set) var funde: [Fundstueck] = []
    @Published var hinweis: String?
    /// Zählt neue Funde. Löst das Vibrieren aus.
    @Published private(set) var neueFunde = 0

    /// Eigene Platten, damit bekannte Cover sofort erkannt werden.
    private var eigene: [Textabgleich.Profil] = []
    private var profilauftrag: Task<Void, Never>?

    /// Zerlegt die Sammlung im Hintergrund, danach geht der Abgleich blitzschnell.
    func setzeEigene(_ pressungen: [Pressung]) {
        profilauftrag?.cancel()
        profilauftrag = Task { [weak self] in
            let fertig = await Task.detached(priority: .utility) { pressungen.map(Textabgleich.Profil.init) }.value
            if !Task.isCancelled { self?.eigene = fertig }
        }
    }
    /// Sagt der Kamera, wo sie gerade Text lesen muss. `nil` heißt: nicht dringend.
    var beiTextbereich: ((CGRect?) -> Void)?
    private var letzterBereich: CGRect?
    private var abgelehnt: [Pressung] = []

    private var verfolger = Verfolger()
    private var datenbank: (any Plattendatenbank)?
    private var bekannteCodes: [String: Treffer?] = [:]
    private var laufendeCodes = Set<String>()
    private var aufgaben: [UUID: Task<Void, Never>] = [:]
    /// Höchstens vier Suchen gleichzeitig, das schont die Discogs-Grenze.
    private let gleichzeitig = 4

    /// Liefert zu einem Ausschnitt des letzten Kamerabilds einen Bildvergleich.
    var bildvergleich: ((CGRect) -> (([Pressung]) async -> [Int: Double])?)?

    func verbinde(_ datenbank: (any Plattendatenbank)?) {
        self.datenbank = datenbank
        hinweis = datenbank == nil ? DiscogsFehler.keinToken.errorDescription : nil
        bekannteCodes = [:]
    }

    func empfange(_ fund: Bildfund, jetzt: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        if marken.seitenverhaeltnis != fund.seitenverhaeltnis { marken.seitenverhaeltnis = fund.seitenverhaeltnis }
        verfolger.verarbeite(fund, jetzt: jetzt)
        defer { zeichnen() }
        guard let datenbank else { return }

        for code in fund.codes { pruefe(code, datenbank) }
        for spur in verfolger.bereit(jetzt: jetzt) where aufgaben.count < gleichzeitig { erkenne(spur, datenbank) }
    }

    private func zeichnen() {
        marken.spuren = verfolger.spuren
        if siehtNichts != verfolger.spuren.isEmpty { siehtNichts = verfolger.spuren.isEmpty }
        // Ohne Discogs-Zugang gibt es nichts nachzuschlagen, also auch nichts zu lesen.
        let bereich = datenbank == nil ? nil : verfolger.textbereich(jetzt: Date().timeIntervalSinceReferenceDate)
        if bereich != letzterBereich { letzterBereich = bereich; beiTextbereich?(bereich) }
    }

    private func erkenne(_ spur: Spur, _ datenbank: any Plattendatenbank) {
        verfolger.startet(spur.id)
        let id = spur.id
        let erkennung = Erkennung(datenbank: datenbank, bildvergleich: bildvergleich?(spur.rahmen), eigene: eigene, abgelehnt: abgelehnt,
                                  vorab: { [weak self] treffer in await self?.uebernimm(treffer, fuer: id) })
        let zeilen = spur.sichereZeilen
        aufgaben[spur.id] = Task { [weak self] in
            do {
                let treffer = try await erkennung.cover(zeilen)
                self?.fertig(spur.id, treffer)
            } catch {
                self?.gescheitert(spur.id, error)
            }
        }
    }

    private func fertig(_ id: UUID, _ treffer: Treffer?) {
        aufgaben[id] = nil
        if let treffer {
            uebernimm(treffer, fuer: id)
        } else {
            hinweis = nil
            verfolger.erfolglos(id, jetzt: Date().timeIntervalSinceReferenceDate)
            zeichnen()
        }
    }

    /// Ist der Preis schon bekannt, soll das Schild nicht kurz auf „Preis lädt“ zurückspringen.
    private func mitBekanntemPreis(_ neu: Treffer) -> Treffer {
        guard neu.preisstand == .laedt,
              let alt = funde.first(where: { $0.treffer.id == neu.id })?.treffer, alt.preisstand == .da else { return neu }
        return alt
    }

    /// „Falsch erkannt“: Platte vergessen und an derselben Stelle den nächstbesten Treffer suchen.
    func verwerfen(_ pressung: Pressung) {
        abgelehnt.append(pressung)
        funde.removeAll { $0.treffer.pressung.gleichesAlbum(wie: pressung) }
        for (code, treffer) in bekannteCodes where treffer?.pressung.gleichesAlbum(wie: pressung) == true {
            bekannteCodes[code] = .some(nil)
        }
        for s in verfolger.spuren {
            if case .gefunden(let t) = s.status, t.pressung.gleichesAlbum(wie: pressung) {
                verfolger.nochEinmal(s.id, jetzt: Date().timeIntervalSinceReferenceDate)
            }
        }
        zeichnen()
    }

    /// Kommt zweimal: erst mit dem Album, dann mit dem Preis.
    private func uebernimm(_ roh: Treffer, fuer id: UUID) {
        let treffer = mitBekanntemPreis(roh)
        // Wurde die Platte während der Suche abgelehnt?
        guard !abgelehnt.contains(where: { $0.gleichesAlbum(wie: treffer.pressung) }) else { return }
        hinweis = treffer.preisstand == .fehler ? "Der Preis ließ sich nicht laden. Tippe auf die Platte, um es noch einmal zu versuchen." : nil
        merke(treffer)
        // Ein Barcode war inzwischen genauer.
        if let spur = verfolger.spuren.first(where: { $0.id == id }), case .gefunden(let alt) = spur.status,
           alt.sicherheit == .pressung, treffer.sicherheit != .pressung { return }
        verfolger.setze(.gefunden(treffer), fuer: id)
        zeichnen()
    }

    private func gescheitert(_ id: UUID, _ fehler: Error) {
        aufgaben[id] = nil
        guard !(fehler is CancellationError) else { return }
        hinweis = fehler.localizedDescription
        verfolger.erfolglos(id, jetzt: Date().timeIntervalSinceReferenceDate + 3)
        zeichnen()
    }

    private func pruefe(_ code: GelesenerCode, _ datenbank: any Plattendatenbank) {
        if let bekannt = bekannteCodes[code.wert] {
            if let treffer = bekannt { zeige(treffer, bei: code.rahmen) }
            return
        }
        guard !Textabgleich.barcodeVarianten(code.wert).isEmpty, laufendeCodes.insert(code.wert).inserted else { return }
        Task { [weak self] in
            do {
                let treffer = try await Erkennung(datenbank: datenbank, abgelehnt: abgelehnt, vorab: { [weak self] vorlaeufig in
                    await self?.zeigeCode(vorlaeufig, bei: code.rahmen)
                }).barcode(code.wert)
                guard let self else { return }
                self.laufendeCodes.remove(code.wert)
                self.bekannteCodes[code.wert] = .some(treffer)
                if let treffer {
                    self.hinweis = nil
                    self.zeigeCode(treffer, bei: code.rahmen)
                } else {
                    self.hinweis = "Der Barcode \(code.wert) steht nicht bei Discogs. Zeig das Cover oder tippe den Titel ein."
                }
            } catch {
                self?.hinweis = error.localizedDescription
                // Kurz warten, damit derselbe Code nicht sofort wieder scheitert.
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                self?.laufendeCodes.remove(code.wert)
            }
        }
    }

    private func zeigeCode(_ roh: Treffer, bei rahmen: CGRect) {
        let treffer = mitBekanntemPreis(roh)
        zeige(treffer, bei: rahmen)
        merke(treffer)
    }

    private func zeige(_ treffer: Treffer, bei rahmen: CGRect) {
        guard let spur = verfolger.spur(bei: rahmen) else { return }
        if case .gefunden(let alt) = spur.status, alt.id == treffer.id, alt.sicherheit == treffer.sicherheit, alt.preisstand == treffer.preisstand { return }
        verfolger.setze(.gefunden(treffer), fuer: spur.id)
        zeichnen()
    }

    private func merke(_ treffer: Treffer) {
        if let i = funde.firstIndex(where: { $0.treffer.pressung.gleichesAlbum(wie: treffer.pressung) }) {
            // Ein genauer Treffer ersetzt einen ungefähren, aber nie umgekehrt.
            if treffer.sicherheit == .pressung || funde[i].treffer.sicherheit != .pressung { funde[i].treffer = treffer }
        } else {
            funde.insert(Fundstueck(id: UUID(), treffer: treffer), at: 0)
            neueFunde += 1
        }
    }

    func leeren() {
        aufgaben.values.forEach { $0.cancel() }
        aufgaben = [:]
        verfolger.leeren()
        funde = []
        abgelehnt = []
        bekannteCodes = [:]
        hinweis = nil
        zeichnen()
    }
}
