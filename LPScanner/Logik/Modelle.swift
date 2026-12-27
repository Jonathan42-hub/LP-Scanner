import Foundation

/// Eine bestimmte Pressung auf Discogs ("Release").
struct Pressung: Codable, Identifiable, Hashable {
    var id: Int
    var kuenstler: String
    var titel: String
    var jahr: String
    var land: String
    var label: String
    var katalognummer: String
    var format: String
    var barcodes: [String]
    var bildKlein: String
    var bildGross: String
    var besitzer: Int
    var suchende: Int
    /// Fasst alle Pressungen desselben Albums zusammen.
    var masterID: Int?

    var name: String { kuenstler.isEmpty ? titel : "\(kuenstler) – \(titel)" }

    /// Kurzbeschreibung der Pressung, z. B. "1977 · Germany · Label X · ABC 123".
    var merkmale: String {
        [jahr, land, label, katalognummer].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var discogsSeite: URL? { URL(string: "https://www.discogs.com/release/\(id)") }

    /// Gleiches Album (egal welche Pressung)?
    func gleichesAlbum(wie andere: Pressung) -> Bool {
        if let a = masterID, let b = andere.masterID { return a == b }
        return Textabgleich.falten(name) == Textabgleich.falten(andere.name)
    }
}

/// Zustand nach dem Goldmine-Standard. `rawValue` ist genau die Schreibweise von Discogs.
enum Zustand: String, Codable, CaseIterable, Identifiable {
    case mint = "Mint (M)"
    case nearMint = "Near Mint (NM or M-)"
    case vgPlus = "Very Good Plus (VG+)"
    case vg = "Very Good (VG)"
    case gPlus = "Good Plus (G+)"
    case good = "Good (G)"
    case fair = "Fair (F)"
    case poor = "Poor (P)"

    var id: String { rawValue }

    var kuerzel: String {
        switch self {
        case .mint: return "M"
        case .nearMint: return "NM"
        case .vgPlus: return "VG+"
        case .vg: return "VG"
        case .gPlus: return "G+"
        case .good: return "G"
        case .fair: return "F"
        case .poor: return "P"
        }
    }

    var deutsch: String {
        switch self {
        case .mint: return "Neu, ungespielt"
        case .nearMint: return "Fast wie neu"
        case .vgPlus: return "Sehr gut, leichte Spuren"
        case .vg: return "Gut, hörbare Spuren"
        case .gPlus: return "Deutlich gebraucht"
        case .good: return "Stark gebraucht"
        case .fair: return "Schlecht"
        case .poor: return "Defekt"
        }
    }
}

/// Was Discogs über den Preis einer Pressung weiß.
struct Preisinfo: Codable, Hashable {
    /// Günstigstes aktuelles Angebot. Das ist ein Angebotspreis, kein Verkaufspreis.
    var guenstigstes: Double?
    var angebote: Int
    /// Preisvorschläge je Zustand (nur, wenn das Discogs-Konto Verkäufer-Einstellungen hat).
    var vorschlaege: [String: Double]
    var waehrung: String
    var stand: Date

    func vorschlag(_ zustand: Zustand) -> Double? { vorschlaege[zustand.rawValue] }

    /// Bester verfügbarer Richtwert für einen Zustand.
    func richtwert(_ zustand: Zustand) -> Double? { vorschlag(zustand) ?? guenstigstes }
}

/// Ergebnis einer Erkennung.
struct Treffer: Identifiable, Hashable {
    enum Sicherheit: Hashable {
        /// Nur das Album ist klar, die Pressung nicht.
        case album
        /// Nur der Künstler war lesbar, das Album ist nach dem Coverbild geraten.
        case vermutung
        /// Barcode oder Katalognummer hat die Pressung bestimmt oder stark eingegrenzt.
        case pressung
    }

    enum Preisstand: Hashable { case laedt, da, fehler }

    var id: Int { pressung.id }
    var pressung: Pressung
    /// Weitere Pressungen desselben Albums, beliebteste zuerst. Enthält auch `pressung`.
    var auswahl: [Pressung]
    var sicherheit: Sicherheit
    /// Günstigste Angebote mehrerer Pressungen.
    var von: Double?
    var bis: Double?
    var waehrung: String
    var preisstand = Preisstand.da

    /// Text für das Preisschild. Ein Fragezeichen heißt: nur vermutet.
    var schild: String { sicherheit == .vermutung ? "\(preistext) ?" : preistext }

    private var preistext: String {
        switch preisstand {
        case .laedt: return "Preis lädt"
        case .fehler: return "Preis fehlt"
        case .da: break
        }
        guard let von else { return "kein Angebot" }
        if let bis, bis >= von * 1.15, bis - von >= 1 {
            return "\(Geld.kurz(von))–\(Geld.kurz(bis, waehrung))"
        }
        return "ab \(Geld.kurz(von, waehrung))"
    }
}

/// Farbe des Preisschilds.
enum Preisstufe { case klein, mittel, hoch, spitze }

/// Ab welchem Betrag ein Preisschild gelb, rot oder violett wird. Alles ist in den Einstellungen änderbar.
struct Preisgrenzen: Hashable {
    static let gelbStandard = 10.0
    static let rotStandard = 40.0
    static let violettStandard = 100.0
    var gelb = gelbStandard
    var rot = rotStandard
    var violett = violettStandard

    func stufe(_ preis: Double?) -> Preisstufe {
        guard let preis else { return .klein }
        if preis >= violett { return .spitze }
        if preis >= rot { return .hoch }
        return preis >= gelb ? .mittel : .klein
    }
}

/// Hell, dunkel oder wie das iPhone.
enum Darstellung: String, CaseIterable, Identifiable {
    case automatisch, hell, dunkel
    var id: String { rawValue }
    var name: String {
        switch self {
        case .automatisch: return "Automatisch"
        case .hell: return "Hell"
        case .dunkel: return "Dunkel"
        }
    }
}

enum Plattform: String, Codable, CaseIterable, Identifiable {
    case ebay, vinted, kleinanzeigen
    var id: String { rawValue }

    var name: String {
        switch self {
        case .ebay: return "eBay"
        case .vinted: return "Vinted"
        case .kleinanzeigen: return "Kleinanzeigen"
        }
    }

    var titelLimit: Int {
        switch self {
        case .ebay: return 80
        case .vinted: return 100
        case .kleinanzeigen: return 65
        }
    }

    /// Längste erlaubte Beschreibung, soweit bekannt.
    var textLimit: Int? { self == .vinted ? 2000 : nil }

    /// Seite, auf der man ein neues Inserat anlegt.
    var adresse: URL {
        switch self {
        case .ebay: return URL(string: "https://www.ebay.de/sl/sell")!
        case .vinted: return URL(string: "https://www.vinted.de/items/new")!
        case .kleinanzeigen: return URL(string: "https://www.kleinanzeigen.de/p-anzeige-aufgeben.html")!
        }
    }
}

/// Eine Platte in der eigenen Sammlung.
struct Platte: Codable, Identifiable, Hashable {
    var id = UUID()
    var pressung: Pressung
    var zustandPlatte: Zustand = .vgPlus
    var zustandHuelle: Zustand = .vgPlus
    var bezahlt: Double?
    var preis: Preisinfo?
    var hinzugefuegt = Date()
    var notiz = ""
    var gelistet: [Plattform] = []
    var verkauftFuer: Double?

    var wert: Double? { preis?.richtwert(zustandPlatte) }
    var gewinn: Double? {
        guard let bezahlt, let erloes = verkauftFuer ?? wert else { return nil }
        return erloes - bezahlt
    }
}

extension Platte {
    /// Kommt in einer neuen App-Version ein Feld dazu, bleiben alte Sammlungen trotzdem lesbar.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(pressung: try c.decode(Pressung.self, forKey: .pressung))
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        zustandPlatte = (try? c.decode(Zustand.self, forKey: .zustandPlatte)) ?? .vgPlus
        zustandHuelle = (try? c.decode(Zustand.self, forKey: .zustandHuelle)) ?? .vgPlus
        bezahlt = try? c.decode(Double.self, forKey: .bezahlt)
        preis = try? c.decode(Preisinfo.self, forKey: .preis)
        hinzugefuegt = (try? c.decode(Date.self, forKey: .hinzugefuegt)) ?? Date()
        notiz = (try? c.decode(String.self, forKey: .notiz)) ?? ""
        gelistet = (try? c.decode([Plattform].self, forKey: .gelistet)) ?? []
        verkauftFuer = try? c.decode(Double.self, forKey: .verkauftFuer)
    }
}

enum Geld {
    static func text(_ wert: Double, _ waehrung: String = "EUR") -> String {
        let cent = Int((abs(wert) * 100).rounded())
        var ganz = String(cent / 100)
        var i = ganz.count - 3
        while i > 0 {
            ganz.insert(".", at: ganz.index(ganz.startIndex, offsetBy: i))
            i -= 3
        }
        let rest = cent % 100
        let vorzeichen = wert < 0 && cent > 0 ? "−" : ""
        return "\(vorzeichen)\(ganz),\(rest < 10 ? "0" : "")\(rest) \(symbol(waehrung))"
    }

    /// Ab 10 ohne Nachkommastellen, damit das Schild lesbar bleibt.
    static func kurz(_ wert: Double, _ waehrung: String? = nil) -> String {
        let zahl: String
        if abs(wert) >= 10 {
            zahl = String(text(wert.rounded()).split(separator: ",")[0])
        } else {
            zahl = String(text(wert).split(separator: " ")[0])
        }
        guard let waehrung else { return zahl }
        return "\(zahl) \(symbol(waehrung))"
    }

    static func symbol(_ code: String) -> String {
        switch code {
        case "EUR": return "€"
        case "USD": return "$"
        case "GBP": return "£"
        default: return code
        }
    }

    /// Versteht "12,50", "12.50", "1.250,00" und "12 €".
    static func lesen(_ eingabe: String) -> Double? {
        var s = eingabe.filter { $0.isNumber || $0 == "," || $0 == "." }
        guard s.contains(where: { $0.isNumber }) else { return nil }
        if s.contains(",") {
            s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else {
            let teile = s.split(separator: ".", omittingEmptySubsequences: false)
            // "1.250" ist eine Tausenderstelle, "12.50" ein Komma.
            if teile.count > 2 || (teile.count == 2 && teile[1].count == 3) {
                s = teile.joined()
            }
        }
        return Double(s)
    }

    static func eingabe(_ wert: Double?) -> String {
        guard let wert else { return "" }
        return String(text(wert).split(separator: " ")[0]).replacingOccurrences(of: ".", with: "")
    }
}
