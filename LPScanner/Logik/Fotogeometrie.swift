import Foundation

/// Die vier Ecken eines Covers im Foto. 0…1, Ursprung oben links.
struct Ecken: Hashable {
    var obenLinks: CGPoint
    var obenRechts: CGPoint
    var untenRechts: CGPoint
    var untenLinks: CGPoint

    static let standard = Ecken(rahmen: CGRect(x: 0.1, y: 0.18, width: 0.8, height: 0.62))

    init(obenLinks: CGPoint, obenRechts: CGPoint, untenRechts: CGPoint, untenLinks: CGPoint) {
        self.obenLinks = obenLinks
        self.obenRechts = obenRechts
        self.untenRechts = untenRechts
        self.untenLinks = untenLinks
    }

    init(rahmen r: CGRect) {
        self.init(obenLinks: CGPoint(x: r.minX, y: r.minY), obenRechts: CGPoint(x: r.maxX, y: r.minY),
                  untenRechts: CGPoint(x: r.maxX, y: r.maxY), untenLinks: CGPoint(x: r.minX, y: r.maxY))
    }

    var alle: [CGPoint] {
        get { [obenLinks, obenRechts, untenRechts, untenLinks] }
        set {
            guard newValue.count == 4 else { return }
            self = Ecken(obenLinks: newValue[0], obenRechts: newValue[1], untenRechts: newValue[2], untenLinks: newValue[3])
        }
    }

    /// Fläche mit Vorzeichen. Positiv, wenn die Ecken im Uhrzeigersinn liegen.
    var flaeche: Double {
        let p = alle
        var s = 0.0
        for i in 0..<4 {
            let a = p[i], b = p[(i + 1) % 4]
            s += Double(a.x * b.y - b.x * a.y)
        }
        return s / 2
    }

    /// Ein ordentliches Viereck: nicht überschlagen, nicht eingedellt und nicht winzig.
    var gueltig: Bool {
        guard flaeche > 0.02 else { return false }
        let p = alle
        return (0..<4).allSatisfy { i in
            let a = p[i], b = p[(i + 1) % 4], c = p[(i + 2) % 4]
            return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) > 0
        }
    }

    /// Größte Bewegung einer Ecke.
    func abstand(zu andere: Ecken) -> Double {
        zip(alle, andere.alle).map { a, b in Double(((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()) }.max() ?? 0
    }

    /// Größe des geraden Bilds. Cover sind quadratisch, deshalb wird fast Quadratisches genau quadratisch.
    func zielgroesse(bild: CGSize, max grenze: CGFloat = 1600) -> CGSize {
        func laenge(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            let dx = (a.x - b.x) * bild.width, dy = (a.y - b.y) * bild.height
            return (dx * dx + dy * dy).squareRoot()
        }
        var b = Swift.max(laenge(obenLinks, obenRechts), laenge(untenLinks, untenRechts), 1)
        var h = Swift.max(laenge(obenLinks, untenLinks), laenge(obenRechts, untenRechts), 1)
        if (0.82...1.22).contains(b / h) { b = Swift.max(b, h); h = b }
        let f = min(1, grenze / Swift.max(b, h))
        return CGSize(width: (b * f).rounded(), height: (h * f).rounded())
    }
}

enum Fotoformat: String, CaseIterable, Identifiable {
    case quadrat, hochformat
    var id: String { rawValue }
    var name: String { self == .quadrat ? "Quadrat" : "Hochformat" }
    func groesse(breite: CGFloat) -> CGSize { CGSize(width: breite, height: self == .quadrat ? breite : (breite * 4 / 3).rounded()) }
}

enum Fotolage {
    /// Platz des Covers auf dem Hintergrund: mittig, mit Rand rundherum.
    static func mittig(_ bild: CGSize, in flaeche: CGSize, anteil: CGFloat = 0.8) -> CGRect {
        guard bild.width > 0, bild.height > 0 else { return .zero }
        let f = min(flaeche.width * anteil / bild.width, flaeche.height * anteil / bild.height)
        let b = bild.width * f, h = bild.height * f
        return CGRect(x: (flaeche.width - b) / 2, y: (flaeche.height - h) / 2, width: b, height: h)
    }

    /// Füllt die ganze Fläche, Überstehendes wird abgeschnitten.
    static func fuellend(_ bild: CGSize, in flaeche: CGSize) -> CGRect {
        guard bild.width > 0, bild.height > 0 else { return .zero }
        let f = max(flaeche.width / bild.width, flaeche.height / bild.height)
        let b = bild.width * f, h = bild.height * f
        return CGRect(x: (flaeche.width - b) / 2, y: (flaeche.height - h) / 2, width: b, height: h)
    }
}

/// Was fotografiert wird. Danach richtet sich die Bearbeitung.
enum Aufnahmeart: String, CaseIterable, Identifiable {
    case vorderseite, rueckseite, platte, schaden
    var id: String { rawValue }

    var name: String {
        switch self {
        case .vorderseite: return "Vorne"
        case .rueckseite: return "Hinten"
        case .platte: return "Platte"
        case .schaden: return "Schaden"
        }
    }

    var hinweis: String {
        switch self {
        case .vorderseite, .rueckseite: return "Leg das Cover hin und halte das iPhone gerade darüber."
        case .platte: return "Leg die Platte auf einen einfarbigen Untergrund."
        case .schaden: return "Geh nah ran. Dieses Foto bleibt unbearbeitet, damit Käufer den Schaden ehrlich sehen."
        }
    }

    /// Cover haben vier Ecken, eine Platte ist rund.
    var hatEcken: Bool { self == .vorderseite || self == .rueckseite }

    var naechste: Aufnahmeart {
        switch self {
        case .vorderseite: return .rueckseite
        case .rueckseite: return .platte
        case .platte, .schaden: return .schaden
        }
    }
}

enum Hintergrund: String, CaseIterable, Identifiable {
    case weiss, passend, eiche, nussbaum, weissholz, marmor, beton, leinen, sand, grau, anthrazit, ohne
    var id: String { rawValue }

    var name: String {
        switch self {
        case .weiss: return "Weiß"
        case .passend: return "Coverfarben"
        case .eiche: return "Eiche"
        case .nussbaum: return "Nussbaum"
        case .weissholz: return "Weißes Holz"
        case .marmor: return "Marmor"
        case .beton: return "Beton"
        case .leinen: return "Leinen"
        case .sand: return "Sand"
        case .grau: return "Grau"
        case .anthrazit: return "Anthrazit"
        case .ohne: return "Ohne"
        }
    }

    /// Bilddatei im App-Paket. Coverfarben werden berechnet.
    var datei: String? { self == .passend || self == .ohne ? nil : "hg_\(rawValue)" }
}

/// Löst von selbst aus, sobald das Cover einen Moment ruhig im Bild liegt.
struct Ruhewaechter {
    static let dauer: TimeInterval = 0.9
    static let toleranz = 0.012
    private var anker: Ecken?
    private var seit: TimeInterval = 0
    /// Schon fotografiert. Erst wieder auslösen, wenn sich das Bild deutlich ändert.
    private var erledigt: Ecken?

    /// Fortschritt 0…1. Bei 1 wird ausgelöst.
    mutating func pruefe(_ ecken: Ecken?, jetzt: TimeInterval) -> Double {
        guard let ecken, ecken.gueltig else {
            anker = nil
            erledigt = nil
            return 0
        }
        if let e = erledigt {
            if ecken.abstand(zu: e) < 0.15 { return 0 }
            erledigt = nil
        }
        guard let a = anker, ecken.abstand(zu: a) < Self.toleranz else {
            anker = ecken
            seit = jetzt
            return 0
        }
        return min(1, (jetzt - seit) / Self.dauer)
    }

    mutating func ausgeloest() {
        erledigt = anker
        anker = nil
    }
}
