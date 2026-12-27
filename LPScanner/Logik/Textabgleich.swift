import Foundation

/// Eine Textzeile, die die Kamera auf einem Cover gelesen hat.
struct Coverzeile: Hashable {
    var text: String
    /// Schrifthöhe im Verhältnis zur Coverhöhe. Künstler und Titel sind meist am größten.
    var hoehe: Double
}

/// Macht aus gelesenem Covertext Suchanfragen und prüft, ob ein Suchergebnis dazu passt.
/// Bewusst ohne Netz und ohne Apple-Kamera-Code, damit es sich testen lässt.
enum Textabgleich {
    /// Wörter, die auf vielen Covern stehen und bei der Suche nur stören.
    static let rauschen: Set<String> = [
        "stereo", "mono", "lp", "vinyl", "record", "records", "rpm", "33", "45", "331", "side", "seite",
        "parental", "advisory", "explicit", "content", "lyrics", "digital", "recording", "remastered",
        "gema", "biem", "made", "germany", "edition", "limited", "deluxe", "www", "com", "gram",
        "dm", "eur", "euro", "chf", "original", "digitally", "sonderangebot", "angebot", "neu",
    ]
    /// Steht eine Zeile nur aus solchen Wörtern da, ist es der Plattenfirma-Aufdruck und nicht der Titel.
    /// Einzeln bleiben sie erlaubt, sonst ginge „Like A Virgin“ verloren.
    private static let firmen: Set<String> = [
        "atlantic", "cbs", "emi", "electrola", "polydor", "ariola", "rca", "warner", "bros", "columbia", "capitol", "philips",
        "decca", "virgin", "island", "epic", "mercury", "elektra", "asylum", "parlophone", "harvest", "vertigo", "motown", "amiga",
        "chrysalis", "geffen", "arista", "teldec", "hansa", "metronome", "set", "the", "and", "a", "in", "of", "by", "on", "to", "from",
    ]
    /// Werbezeilen wie „Including the hit single …“ oder „Produced by …“.
    private static let werbung: Set<String> = ["including", "includes", "featuring", "produced", "enthalt", "inklusive", "unverkauflich"]
    private static let fuellwoerter: Set<String> = [
        "the", "a", "an", "and", "of", "der", "die", "das", "und", "feat", "ft", "les", "la", "le",
    ]

    /// Klein, ohne Akzente, nur Buchstaben, Ziffern und einfache Leerzeichen.
    static func falten(_ text: String) -> String {
        let s = text
            .replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
        return s.split { !($0.isLetter || $0.isNumber) }.joined(separator: " ")
    }

    static func woerter(_ text: String) -> [String] {
        falten(text).split(separator: " ").map(String.init)
    }

    private static func brauchbar(_ zeile: Coverzeile) -> [String] {
        woerter(zeile.text).filter { $0.count > 1 && !rauschen.contains($0) }
    }

    /// Brauchbare Wörter mit ihrer echten Schreibweise. Discogs soll „Nachtfähre“ suchen, nicht „nachtfahre“.
    private static func suchwoerter(_ zeile: Coverzeile) -> [(String, String)] {
        zeile.text.split { !($0.isLetter || $0.isNumber || "'’".contains($0)) }.compactMap { teil in
            let w = falten(String(teil))
            guard w.count > 1, !rauschen.contains(w) else { return nil }
            return (w, teil.lowercased())
        }
    }

    /// Suchanfragen, die aussichtsreichste zuerst.
    ///
    /// Discogs findet nur, was alle Wörter enthält. Ein einziger Lesefehler lässt die Suche also leer ausgehen.
    /// Deshalb folgen auf die volle Anfrage ihre Hälften: Steckt der Fehler in der einen, ist die andere sauber.
    static func suchanfragen(_ zeilen: [Coverzeile]) -> [String] {
        var nuetzlich = zeilen.filter { !brauchbar($0).isEmpty }
        let ohneAufdruck = nuetzlich.filter { z in
            let w = brauchbar(z)
            return !w.allSatisfy { firmen.contains($0) || ($0.count < 4 && $0.allSatisfy(\.isNumber)) } && !w.contains { werbung.contains($0) }
        }
        if !ohneAufdruck.isEmpty { nuetzlich = ohneAufdruck }
        let sortiert = nuetzlich.sorted { $0.hoehe != $1.hoehe ? $0.hoehe > $1.hoehe : $0.text < $1.text }
        guard let groesste = sortiert.first?.hoehe else { return [] }

        // Alles, was deutlich kleiner als die Hauptschrift ist, ist selten Künstler oder Titel.
        let gross = sortiert.filter { $0.hoehe >= groesste * 0.3 }
        func worte(_ auswahl: ArraySlice<Coverzeile>, max: Int) -> [String] {
            var gesehen = Set<String>()
            return Array(auswahl.flatMap { suchwoerter($0) }.filter { gesehen.insert($0.0).inserted }.map { repariert($0.1) }.prefix(max))
        }

        var ergebnis: [String] = []
        func dazu(_ w: [String]) {
            let t = w.joined(separator: " ")
            // Ein kurzes Einzelwort wie "the" findet alles und nichts.
            guard w.count > 1 || t.count >= 3, !w.allSatisfy({ fuellwoerter.contains($0) }), !ergebnis.contains(t) else { return }
            ergebnis.append(t)
        }
        dazu(worte(gross.prefix(3), max: 7))
        let kern = worte(gross.prefix(2), max: 6)
        dazu(kern)
        // Zwei Zeilen sind meist Künstler und Titel. Eine lange Zeile wird in der Mitte geteilt.
        if gross.count > 1 {
            dazu(worte(gross.prefix(1), max: 6))
            dazu(worte(gross.dropFirst().prefix(1), max: 6))
        }
        if kern.count > 1 {
            let mitte = (kern.count + 1) / 2
            dazu(Array(kern.prefix(mitte)))
            dazu(Array(kern.dropFirst(mitte)))
        }
        if gross.count > 1 {
            // Je ein markantes Wort aus beiden Zeilen, falls in beiden etwas falsch gelesen wurde.
            let a = worte(gross.prefix(1), max: 6).sorted { $0.count > $1.count }, b = worte(gross.dropFirst().prefix(1), max: 6).sorted { $0.count > $1.count }
            if let x = a.first, let y = b.first, a.count + b.count > 2 {
                dazu([x, y])
                if let z = b.dropFirst().first, z.count > 2 { dazu([x, z]) } else if let z = a.dropFirst().first, z.count > 2 { dazu([z, y]) }
            }
        }
        if gross.count > 2 { dazu(worte(gross.dropFirst(2).prefix(1), max: 6)) }
        if gross.count == 1 { dazu(worte(sortiert.dropFirst().prefix(1), max: 6)) }
        return Array(ergebnis.prefix(7))
    }

    /// Ziffern mitten in Wörtern sind fast immer Lesefehler: "invisi6le" → "invisible".
    static func repariert(_ wort: String) -> String {
        let ziffern = wort.filter(\.isNumber).count
        guard ziffern > 0, wort.count - ziffern >= 2, ziffern <= 2, wort.first?.isNumber == false || wort.count - ziffern >= 3,
              !(wort.hasSuffix("st") || wort.hasSuffix("nd") || wort.hasSuffix("rd") || wort.hasSuffix("th")) || wort.first?.isNumber == false
        else { return wort }
        let tausch: [Character: Character] = ["0": "o", "1": "l", "5": "s", "6": "b", "8": "b"]
        return String(wort.map { tausch[$0] ?? $0 })
    }

    /// Zeilen, die wie eine Katalognummer aussehen, z. B. "SHVL 804" oder "1C 064-04 243".
    static func katalognummern(_ zeilen: [Coverzeile]) -> [String] {
        var ergebnis: [String] = []
        for zeile in zeilen {
            let t = zeile.text.uppercased().trimmingCharacters(in: .whitespaces)
            let ziffern = t.filter { $0.isNumber }.count
            let buchstaben = t.filter { $0.isLetter }.count
            let erlaubt = t.allSatisfy { $0.isNumber || ($0.isLetter && $0.isASCII) || " -./".contains($0) }
            guard erlaubt, (4...16).contains(t.count), ziffern >= 3, buchstaben <= 6 else { continue }
            // Jahreszahlen, Laufzeiten und reine Barcode-Ziffern ausschließen.
            if buchstaben == 0 && (ziffern <= 4 || ziffern >= 11) { continue }
            if !ergebnis.contains(t) { ergebnis.append(t) }
        }
        return ergebnis
    }

    /// Gelesene Wörter, einmal für viele Vergleiche vorbereitet.
    struct Lesung {
        let woerter: Set<String>
        fileprivate let gerueste: Set<String>
        fileprivate let zeichen: [[UInt8]]

        init(_ woerter: Set<String>) {
            self.woerter = woerter
            gerueste = Set(woerter.map(Textabgleich.geruest))
            zeichen = woerter.map { Array($0.utf8) }
        }

        func enthaelt(_ wort: String) -> Bool { enthaelt(wort, Textabgleich.geruest(wort), Array(wort.utf8)) }

        /// Kleine Lesefehler ("Rurnours") sollen nicht stören.
        fileprivate func enthaelt(_ wort: String, _ geruest: String, _ w: [UInt8]) -> Bool {
            if woerter.contains(wort) || gerueste.contains(geruest) { return true }
            let erlaubt = w.count >= 8 ? 2 : (w.count >= 5 ? 1 : 0)
            guard erlaubt > 0 else { return false }
            return zeichen.contains { z in
                // Fast immer stimmt der Anfang oder das Ende. Das spart die teure Zählung.
                abs(z.count - w.count) <= erlaubt && (z.first == w.first || z.last == w.last) && Textabgleich.abstand(z, w) <= erlaubt
            }
        }
    }

    /// Buchstaben, die eine Kamera leicht verwechselt, werden gleichgesetzt: "Wall", "Wa1l" und "WaIl" ergeben dasselbe.
    static func geruest(_ wort: String) -> String {
        var a: [UInt8] = []
        a.reserveCapacity(wort.utf8.count)
        for b in wort.utf8 {
            switch b {
            case UInt8(ascii: "1"), UInt8(ascii: "i"): a.append(UInt8(ascii: "l"))
            case UInt8(ascii: "0"): a.append(UInt8(ascii: "o"))
            case UInt8(ascii: "5"): a.append(UInt8(ascii: "s"))
            case UInt8(ascii: "6"), UInt8(ascii: "8"): a.append(UInt8(ascii: "b"))
            case UInt8(ascii: "q"), UInt8(ascii: "9"): a.append(UInt8(ascii: "g"))
            case UInt8(ascii: "v"): a.append(UInt8(ascii: "u"))
            case UInt8(ascii: "n") where a.last == UInt8(ascii: "r"): a[a.count - 1] = UInt8(ascii: "m")
            default: a.append(b)
            }
        }
        return String(decoding: a, as: UTF8.self)
    }

    /// Künstler und Titel, fertig zerlegt. Für die eigene Sammlung wird das nur einmal gerechnet.
    struct Profil {
        fileprivate struct Wort { let text: String; let geruest: String; let zeichen: [UInt8]; let gewicht: Double }
        let pressung: Pressung
        fileprivate let kuenstler: [Wort]
        fileprivate let titel: [Wort]

        init(_ p: Pressung) {
            pressung = p
            // Bei Samplern steht "Various" auf Discogs, aber nie auf dem Cover.
            kuenstler = p.kuenstler.lowercased().hasPrefix("various") ? [] : Self.zerlegt(p.kuenstler)
            titel = Self.zerlegt(p.titel)
        }

        private static func zerlegt(_ text: String) -> [Wort] {
            let alle = woerter(text)
            let wichtig = alle.filter { !fuellwoerter.contains($0) }
            return (wichtig.isEmpty ? alle : wichtig).map {
                Wort(text: $0, geruest: Textabgleich.geruest($0), zeichen: Array($0.utf8), gewicht: Double(min($0.count, 8)))
            }
        }
    }

    static func passung(_ pressung: Pressung, gelesen: Set<String>) -> Double { passung(Profil(pressung), Lesung(gelesen)) }
    static func passung(_ pressung: Pressung, _ lesung: Lesung) -> Double { passung(Profil(pressung), lesung) }

    /// 0 = passt gar nicht, 1 = Künstler und Titel stehen beide auf dem Cover.
    static func passung(_ profil: Profil, _ lesung: Lesung) -> Double {
        switch (abdeckung(profil.kuenstler, lesung), abdeckung(profil.titel, lesung)) {
        case let (k?, t?):
            // Nur der Künstler reicht nicht, sonst träfe jedes seiner Alben zu.
            return t < 0.4 ? 0.5 * k : 0.5 * k + 0.5 * t
        case let (nil, t?): return t * 0.9
        case let (k?, nil): return k * 0.5
        default: return 0
        }
    }

    static func kuenstlerGelesen(_ pressung: Pressung, _ lesung: Lesung) -> Bool {
        falten(pressung.kuenstler).count >= 3 && (abdeckung(Profil(pressung).kuenstler, lesung) ?? 0) >= 0.99
    }

    /// Welcher Anteil der Wörter wurde gelesen? Lange Wörter zählen mehr.
    private static func abdeckung(_ soll: [Profil.Wort], _ lesung: Lesung) -> Double? {
        guard !soll.isEmpty else { return nil }
        var summe = 0.0, gewicht = 0.0
        for w in soll {
            gewicht += w.gewicht
            if lesung.enthaelt(w.text, w.geruest, w.zeichen) { summe += w.gewicht }
        }
        return summe / gewicht
    }

    static let mindestpassung = 0.6

    static func enthaelt(_ gelesen: Set<String>, _ wort: String) -> Bool { gelesen.contains(wort) || Lesung(gelesen).enthaelt(wort) }

    static func abstand(_ a: String, _ b: String) -> Int { abstand(Array(a.utf8), Array(b.utf8)) }

    /// Levenshtein-Abstand: Wie viele Zeichen müsste man ändern?
    fileprivate static func abstand(_ x: [UInt8], _ y: [UInt8]) -> Int {
        if x.isEmpty || y.isEmpty { return max(x.count, y.count) }
        var zeile = Array(0...y.count)
        for i in 1...x.count {
            var diagonal = zeile[0]
            zeile[0] = i
            for j in 1...y.count {
                let alt = zeile[j]
                zeile[j] = min(alt + 1, zeile[j - 1] + 1, diagonal + (x[i - 1] == y[j - 1] ? 0 : 1))
                diagonal = alt
            }
        }
        return zeile[y.count]
    }

    /// Schreibweisen, unter denen ein Barcode bei Discogs stehen kann.
    static func barcodeVarianten(_ code: String) -> [String] {
        let z = code.filter { $0.isNumber }
        guard z.count >= 8 else { return [] }
        // Das iPhone meldet amerikanische UPC-Codes als EAN mit einer Null davor.
        if z.count == 13, z.hasPrefix("0") { return [String(z.dropFirst()), z] }
        return [z]
    }
}
