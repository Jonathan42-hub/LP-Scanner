import Foundation

struct GelesenerText: Hashable {
    var text: String
    var rahmen: CGRect
    /// Die Texterkennung ist sich ganz sicher. Dann genügt ein einziges Bild.
    var sicher = false
}

struct GelesenerCode: Hashable {
    var wert: String
    var rahmen: CGRect
}

/// Was die Kamera in einem einzelnen Bild gesehen hat.
/// Alle Rahmen sind 0…1, Ursprung oben links.
struct Bildfund {
    var cover: [CGRect]
    var texte: [GelesenerText]
    var codes: [GelesenerCode]
    /// Breite / Höhe des Kamerabilds.
    var seitenverhaeltnis: Double
}

/// Ein Cover, das über mehrere Kamerabilder hinweg verfolgt wird.
struct Spur: Identifiable {
    enum Status {
        case liest
        case sucht
        case gefunden(Treffer)
        case unbekannt
        case fehler(String)
    }

    let id: UUID
    var rahmen: CGRect
    var status: Status = .liest
    var bilder = 1
    var zuletzt: TimeInterval
    var seit: TimeInterval = 0
    /// Gefaltete Zeile → beste Lesung, wie oft gesehen, größte Schrift.
    var zeilen: [String: (text: String, anzahl: Int, hoehe: Double)] = [:]
    var versuche = 0
    var naechsterVersuch: TimeInterval = 0
    var fremdeBilder = 0
    /// Wörter, mit denen gesucht wurde. Tauchen sie nicht mehr auf, liegt dort eine andere Platte.
    var kern = Set<String>() { didSet { kernlesung = Textabgleich.Lesung(kern) } }
    fileprivate(set) var kernlesung = Textabgleich.Lesung([])
    /// Genug Text für eine Suche. Wird nur neu berechnet, wenn Text dazukommt.
    fileprivate(set) var suchbar = false
    /// Kein Rechteck erkannt, sondern einfach die Bildmitte.
    var istMitte = false

    /// Zeilen, die mindestens zweimal gleich gelesen wurden. Filtert Flackern heraus.
    var sichereZeilen: [Coverzeile] {
        zeilen.values.filter { $0.anzahl >= 2 }.map { Coverzeile(text: $0.text, hoehe: $0.hoehe) }
    }

    var sichereWoerter: Set<String> {
        Set(sichereZeilen.flatMap { Textabgleich.woerter($0.text) })
    }

    var istGefunden: Bool { if case .gefunden = status { return true } else { return false } }
}

/// Ordnet die Funde aufeinanderfolgender Bilder denselben Covern zu,
/// damit Preisschilder ruhig an ihrer Platte kleben.
struct Verfolger {
    private(set) var spuren: [Spur] = []
    static let vergessenNach: TimeInterval = 1.5
    static let maxVersuche = 3
    private var letztesCover: TimeInterval = -10

    mutating func verarbeite(_ fund: Bildfund, jetzt: TimeInterval) {
        var frei = Self.ohneVerschachtelte(fund.cover)
        if !frei.isEmpty { letztesCover = jetzt }

        // Ohne erkanntes Rechteck gilt die Bildmitte als Cover (z. B. Cover randlos im Bild).
        let mitteAktiv = frei.isEmpty && jetzt - letztesCover > 0.8
        if mitteAktiv, !fund.texte.isEmpty || !fund.codes.isEmpty {
            frei = [Self.mitte(fund.seitenverhaeltnis)]
        }

        for i in spuren.indices {
            guard let treffer = frei.indices.max(by: {
                Self.ueberlappung(frei[$0], spuren[i].rahmen) < Self.ueberlappung(frei[$1], spuren[i].rahmen)
            }), Self.ueberlappung(frei[treffer], spuren[i].rahmen) > 0.3 else { continue }
            let ziel = frei.remove(at: treffer)
            spuren[i].rahmen = Self.mischen(spuren[i].rahmen, ziel, 0.55)
            spuren[i].zuletzt = jetzt
            spuren[i].bilder += 1
            spuren[i].istMitte = mitteAktiv
        }
        for r in frei { spuren.append(Spur(id: UUID(), rahmen: r, zuletzt: jetzt, seit: jetzt, istMitte: mitteAktiv)) }
        spuren.removeAll { jetzt - $0.zuletzt > Self.vergessenNach }

        for i in spuren.indices where spuren[i].zuletzt == jetzt {
            let feld = spuren[i].rahmen.insetBy(dx: -0.03 * spuren[i].rahmen.width, dy: -0.03 * spuren[i].rahmen.height)
            lies(fund.texte.filter { feld.contains(CGPoint(x: $0.rahmen.midX, y: $0.rahmen.midY)) }, in: i)
        }
    }

    private mutating func lies(_ texte: [GelesenerText], in i: Int) {
        let hoehe = max(Double(spuren[i].rahmen.height), 0.01)
        var bekannt = 0, neu = 0
        let kern = spuren[i].kernlesung
        for t in texte {
            let schluessel = Textabgleich.falten(t.text)
            guard schluessel.count >= 2 else { continue }
            let h = Double(t.rahmen.height) / hoehe
            if !kern.woerter.isEmpty { for w in schluessel.split(separator: " ").map(String.init) where w.count >= 4 {
                if kern.enthaelt(w) { bekannt += 1 } else { neu += 1 }
            } }
            if var z = spuren[i].zeilen[schluessel] {
                z.anzahl += t.sicher ? 2 : 1
                z.hoehe = max(z.hoehe, h)
                spuren[i].zeilen[schluessel] = z
            } else if spuren[i].zeilen.count < 60 {
                spuren[i].zeilen[schluessel] = (t.text, t.sicher ? 2 : 1, h)
            }
        }
        if !texte.isEmpty, !spuren[i].suchbar { spuren[i].suchbar = !Textabgleich.suchanfragen(spuren[i].sichereZeilen).isEmpty }
        // Liegt plötzlich eine andere Platte an derselben Stelle? Dann neu anfangen.
        if !kern.woerter.isEmpty, neu >= 1, bekannt == 0 {
            spuren[i].fremdeBilder += 1
        } else if bekannt > 0 {
            spuren[i].fremdeBilder = 0
        }
        if spuren[i].fremdeBilder >= 3 {
            let alt = spuren[i]
            spuren[i] = Spur(id: UUID(), rahmen: alt.rahmen, zuletzt: alt.zuletzt, seit: alt.zuletzt, istMitte: alt.istMitte)
        }
    }

    /// Wo muss die Kamera gerade Text lesen? `nil` heißt: nirgends dringend.
    /// Nur die offenen Cover zu lesen statt des ganzen Bilds spart die meiste Rechenzeit.
    func textbereich(jetzt: TimeInterval) -> CGRect? {
        var bereich: CGRect?
        for s in spuren {
            // Nach acht Sekunden ohne Ergebnis ist es wohl kein Cover, sondern ein Tisch oder Bild.
            guard case .liest = s.status, jetzt - s.seit < 8 else { continue }
            let r = s.rahmen.insetBy(dx: -0.05 * s.rahmen.width, dy: -0.05 * s.rahmen.height)
            bereich = bereich?.union(r) ?? r
        }
        // Ein Hauch Abstand zum Rand: Schon ein Rundungsfehler über 1 hinaus lässt Vision das Bild ablehnen.
        let ganz = CGRect(x: 0.002, y: 0.002, width: 0.996, height: 0.996)
        guard let b = bereich?.intersection(ganz), !b.isNull, b.width > 0.05, b.height > 0.05 else { return nil }
        return b
    }

    /// Rechnet einen Rahmen, der sich auf einen Ausschnitt bezieht, auf das ganze Bild um.
    static func ausAusschnitt(_ r: CGRect, _ a: CGRect) -> CGRect {
        CGRect(x: a.minX + r.minX * a.width, y: a.minY + r.minY * a.height, width: r.width * a.width, height: r.height * a.height)
    }

    /// Die Platte wurde abgelehnt: von vorn suchen.
    mutating func nochEinmal(_ id: UUID, jetzt: TimeInterval) {
        guard let i = spuren.firstIndex(where: { $0.id == id }) else { return }
        spuren[i].status = .liest
        spuren[i].versuche = 0
        spuren[i].naechsterVersuch = 0
        spuren[i].seit = jetzt
    }

    /// Cover, die genug Text haben und jetzt nachgeschlagen werden sollten.
    func bereit(jetzt: TimeInterval) -> [Spur] {
        spuren.filter {
            guard case .liest = $0.status else { return false }
            return $0.bilder >= 2 && $0.versuche < Self.maxVersuche && jetzt >= $0.naechsterVersuch && $0.suchbar
        }
    }

    mutating func setze(_ status: Spur.Status, fuer id: UUID) {
        guard let i = spuren.firstIndex(where: { $0.id == id }) else { return }
        spuren[i].status = status
        if spuren[i].istGefunden, spuren[i].kern.isEmpty { spuren[i].kern = spuren[i].sichereWoerter }
    }

    mutating func startet(_ id: UUID) {
        guard let i = spuren.firstIndex(where: { $0.id == id }) else { return }
        spuren[i].status = .sucht
        spuren[i].versuche += 1
        spuren[i].kern = spuren[i].sichereWoerter
    }

    /// Nichts gefunden: später mit mehr Text noch einmal, nach drei Versuchen aufgeben.
    mutating func erfolglos(_ id: UUID, jetzt: TimeInterval) {
        guard let i = spuren.firstIndex(where: { $0.id == id }) else { return }
        spuren[i].status = spuren[i].versuche >= Self.maxVersuche ? .unbekannt : .liest
        spuren[i].naechsterVersuch = jetzt + 2
    }

    /// Das Cover, auf dem der Barcode liegt.
    func spur(bei rahmen: CGRect) -> Spur? {
        spuren.first { $0.rahmen.contains(CGPoint(x: rahmen.midX, y: rahmen.midY)) }
    }

    mutating func leeren() { spuren = [] }

    // MARK: Geometrie

    static func mitte(_ verhaeltnis: Double) -> CGRect {
        let breite = 0.86, hoehe = min(0.9, breite * verhaeltnis)
        return CGRect(x: (1 - breite) / 2, y: (1 - hoehe) / 2, width: breite, height: hoehe)
    }

    static func ueberlappung(_ a: CGRect, _ b: CGRect) -> Double {
        let s = a.intersection(b)
        guard !s.isNull, !s.isEmpty else { return 0 }
        let flaeche = Double(s.width * s.height)
        return flaeche / (Double(a.width * a.height) + Double(b.width * b.height) - flaeche)
    }

    static func mischen(_ a: CGRect, _ b: CGRect, _ t: Double) -> CGRect {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * CGFloat(t) }
        return CGRect(x: m(a.minX, b.minX), y: m(a.minY, b.minY), width: m(a.width, b.width), height: m(a.height, b.height))
    }

    /// Rechtecke im Artwork wegwerfen und nur das äußere Cover behalten,
    /// außer das äußere ist eine Kiste oder Wand mit mehreren Covern darin.
    static func ohneVerschachtelte(_ alle: [CGRect]) -> [CGRect] {
        func drin(_ klein: CGRect, _ gross: CGRect) -> Bool {
            let s = klein.intersection(gross)
            guard !s.isNull, klein.width * klein.height < gross.width * gross.height else { return false }
            return s.width * s.height > 0.8 * klein.width * klein.height
        }
        func flaeche(_ r: CGRect) -> CGFloat { r.width * r.height }
        let behaelter = alle.filter { r in
            let innen = alle.filter { drin($0, r) && flaeche($0) > 0.12 * flaeche(r) }
            let nebeneinander = innen.filter { a in innen.contains { $0 != a && ueberlappung($0, a) < 0.1 } }
            return nebeneinander.count >= 2 && nebeneinander.map(flaeche).reduce(0, +) > 0.45 * flaeche(r)
        }
        let rest = alle.filter { !behaelter.contains($0) }
        var ergebnis: [CGRect] = []
        for r in rest.sorted(by: { flaeche($0) > flaeche($1) })
        where !ergebnis.contains(where: { drin(r, $0) || ueberlappung(r, $0) > 0.6 }) {
            ergebnis.append(r)
        }
        return ergebnis
    }

    /// Rechnet einen 0…1-Rahmen in Bildschirmpunkte um, wenn das Kamerabild
    /// die Fläche füllt und an den Rändern abgeschnitten wird.
    static func aufBildschirm(_ r: CGRect, bild verhaeltnis: Double, flaeche: CGSize) -> CGRect {
        guard flaeche.height > 0, verhaeltnis > 0 else { return .zero }
        let v = CGFloat(verhaeltnis)
        let breite: CGFloat, hoehe: CGFloat
        if flaeche.width / flaeche.height > v {
            breite = flaeche.width; hoehe = breite / v
        } else {
            hoehe = flaeche.height; breite = hoehe * v
        }
        let dx = (flaeche.width - breite) / 2, dy = (flaeche.height - hoehe) / 2
        return CGRect(x: r.minX * breite + dx, y: r.minY * hoehe + dy, width: r.width * breite, height: r.height * hoehe)
    }
}
