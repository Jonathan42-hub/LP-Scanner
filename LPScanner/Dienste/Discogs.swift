import Foundation

enum DiscogsFehler: LocalizedError, Equatable {
    case keinToken, tokenFalsch, zuVieleAnfragen, keinNetz, server(Int), unlesbar

    var errorDescription: String? {
        switch self {
        case .keinToken: return "Trage zuerst deinen Discogs-Token in den Einstellungen ein."
        case .tokenFalsch: return "Discogs lehnt den Token ab. Prüfe ihn in den Einstellungen."
        case .zuVieleAnfragen: return "Discogs erlaubt 60 Anfragen pro Minute. Warte kurz und versuche es noch einmal."
        case .keinNetz: return "Keine Verbindung zu Discogs. Prüfe dein Internet."
        case .server(let code): return "Discogs antwortet mit Fehler \(code). Versuche es später noch einmal."
        case .unlesbar: return "Die Antwort von Discogs war unlesbar."
        }
    }
}

struct Pressungsdetails: Hashable {
    var titelliste: [String]
    var genres: [String]
}

/// Alles, was die App von Discogs braucht. Als Protokoll, damit Tests eine Attrappe nutzen können.
protocol Plattendatenbank: Sendable {
    func suche(text: String) async throws -> [Pressung]
    func suche(barcode: String) async throws -> [Pressung]
    func suche(katalognummer: String) async throws -> [Pressung]
    /// `nebenbei` lässt dem Scanner den Vortritt.
    func preis(_ id: Int, mitVorschlaegen: Bool, nebenbei: Bool) async throws -> Preisinfo
    func details(_ id: Int) async throws -> Pressungsdetails
    /// Wie viel vom Anfragelimit in der letzten Minute verbraucht wurde, 0…1.
    func auslastung() async -> Double
}

extension Plattendatenbank {
    func auslastung() async -> Double { 0 }
    func preis(_ id: Int, mitVorschlaegen: Bool) async throws -> Preisinfo {
        try await preis(id, mitVorschlaegen: mitVorschlaegen, nebenbei: false)
    }
}

actor Discogs: Plattendatenbank {
    private let token: String
    private var zeitpunkte: [Date] = []
    /// Laufende Suchen. Fragen zwei Cover dasselbe, geht nur eine Anfrage raus.
    private var laufend: [String: Task<[Pressung], Error>] = [:]
    private var speicher: Speicher
    private let datei: URL?
    private var schreibtGleich = false
    /// Discogs erlaubt, Daten höchstens sechs Stunden lang anzuzeigen, bevor man neu fragt.
    static let haltbarkeit: TimeInterval = 6 * 3600

    /// Bleibt auch nach dem Schließen der App erhalten. Bekannte Platten sind dadurch sofort da.
    struct Speicher: Codable {
        struct Suche: Codable { var stand: Date; var treffer: [Pressung] }
        var suchen: [String: Suche] = [:]
        var preise: [Int: Preisinfo] = [:]

        mutating func aufraeumen(_ jetzt: Date = Date()) {
            suchen = suchen.filter { jetzt.timeIntervalSince($0.value.stand) < Discogs.haltbarkeit }
            preise = preise.filter { jetzt.timeIntervalSince($0.value.stand) < Discogs.haltbarkeit }
        }
    }
    private var detailspeicher: [Int: Pressungsdetails] = [:]
    /// Ohne Verkäufer-Einstellungen gibt es keine Vorschläge. Dann nicht jedes Mal neu fragen.
    private var vorschlaegeGesperrt = false

    init(token: String, datei: URL? = nil) {
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.datei = datei
        var geladen = datei.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Speicher.self, from: $0) } ?? Speicher()
        geladen.aufraeumen()
        speicher = geladen
    }

    static var standarddatei: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Discogs.json")
    }

    /// Sammelt Änderungen zwei Sekunden lang und schreibt sie dann in einem Rutsch.
    private func merken() {
        guard let datei, !schreibtGleich else { return }
        schreibtGleich = true
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            schreibtGleich = false
            speicher.aufraeumen()
            try? JSONEncoder().encode(speicher).write(to: datei, options: .atomic)
        }
    }

    func suche(text: String) async throws -> [Pressung] { try await suche(["q": text]) }
    func suche(katalognummer: String) async throws -> [Pressung] { try await suche(["catno": katalognummer]) }

    func suche(barcode: String) async throws -> [Pressung] {
        for variante in Textabgleich.barcodeVarianten(barcode) {
            let treffer = try await suche(["barcode": variante])
            if !treffer.isEmpty { return treffer }
        }
        return []
    }

    private func suche(_ felder: [String: String]) async throws -> [Pressung] {
        var alle = felder
        alle["type"] = "release"
        alle["format"] = "Vinyl"
        alle["per_page"] = "50"
        let schluessel = alle.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        if let bekannt = speicher.suchen[schluessel], Date().timeIntervalSince(bekannt.stand) < Self.haltbarkeit {
            return bekannt.treffer
        }
        if let schon = laufend[schluessel] { return try await schon.value }
        let felderFest = alle
        let auftrag = Task { try DiscogsLeser.suche(try await lade("/database/search", felderFest)) }
        laufend[schluessel] = auftrag
        defer { laufend[schluessel] = nil }
        let treffer = try await auftrag.value
        speicher.suchen[schluessel] = .init(stand: Date(), treffer: treffer)
        merken()
        return treffer
    }

    func preis(_ id: Int, mitVorschlaegen: Bool, nebenbei: Bool) async throws -> Preisinfo {
        if let p = speicher.preise[id], Date().timeIntervalSince(p.stand) < Self.haltbarkeit,
           !mitVorschlaegen || !p.vorschlaege.isEmpty || vorschlaegeGesperrt { return p }
        var info = try DiscogsLeser.statistik(try await lade("/marketplace/stats/\(id)", ["curr_abbr": "EUR"], nebenbei: nebenbei))
        if mitVorschlaegen, !vorschlaegeGesperrt {
            do {
                let (werte, waehrung) = try DiscogsLeser.vorschlaege(try await lade("/marketplace/price_suggestions/\(id)", [:], nebenbei: nebenbei))
                // Nur mischen, wenn beide Preise dieselbe Währung haben.
                if werte.isEmpty || info.guenstigstes == nil || waehrung == info.waehrung {
                    info.vorschlaege = werte
                    if !werte.isEmpty { info.waehrung = waehrung }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Die Vorschläge sind ein Zusatz. Fehlen sie, bleibt das günstigste Angebot trotzdem sichtbar.
                if case DiscogsFehler.server(404) = error { vorschlaegeGesperrt = true }
                if case DiscogsFehler.tokenFalsch = error { vorschlaegeGesperrt = true }
            }
        }
        speicher.preise[id] = info
        merken()
        return info
    }

    func details(_ id: Int) async throws -> Pressungsdetails {
        if let d = detailspeicher[id] { return d }
        let d = try DiscogsLeser.details(try await lade("/releases/\(id)", ["curr_abbr": "EUR"]))
        detailspeicher[id] = d
        return d
    }

    func auslastung() -> Double {
        let jetzt = Date()
        return Double(zeitpunkte.filter { jetzt.timeIntervalSince($0) <= 60 }.count) / 55
    }

    // MARK: Netz

    /// Eigene Sitzung: hält die Verbindung offen, damit nicht jede Anfrage neu verhandelt wird.
    private static let netz: URLSession = {
        let k = URLSessionConfiguration.default
        k.httpMaximumConnectionsPerHost = 6
        k.timeoutIntervalForRequest = 15
        k.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: k)
    }()

    /// Hält die Grenze von 60 Anfragen pro Minute ein, indem es bei Bedarf wartet.
    /// Das Auffrischen der Sammlung bekommt höchstens die Hälfte, damit der Scanner nie warten muss.
    private func drosseln(grenze: Int) async throws {
        while true {
            let jetzt = Date()
            zeitpunkte.removeAll { jetzt.timeIntervalSince($0) > 60 }
            if zeitpunkte.count < grenze { zeitpunkte.append(jetzt); return }
            // Warten, bis genug alte Anfragen aus der Minute herausgefallen sind.
            let warten = max(0.2, 60.2 - jetzt.timeIntervalSince(zeitpunkte[zeitpunkte.count - grenze]))
            try await Task.sleep(nanoseconds: UInt64(warten * 1_000_000_000))
        }
    }

    private func lade(_ pfad: String, _ felder: [String: String], nebenbei: Bool = false) async throws -> Data {
        guard !token.isEmpty else { throw DiscogsFehler.keinToken }
        var teile = URLComponents(string: "https://api.discogs.com\(pfad)")!
        if !felder.isEmpty {
            teile.queryItems = felder.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            // URLComponents lässt "+" stehen, Server lesen es aber als Leerzeichen.
            teile.percentEncodedQuery = teile.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        var anfrage = URLRequest(url: teile.url!)
        anfrage.timeoutInterval = 20
        anfrage.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        anfrage.setValue("HaeckerLPScanner/1.0", forHTTPHeaderField: "User-Agent")

        for versuch in 0..<2 {
            try await drosseln(grenze: nebenbei ? 30 : 55)
            let daten: Data, antwort: URLResponse
            do {
                (daten, antwort) = try await Self.netz.data(for: anfrage)
            } catch is CancellationError {
                throw CancellationError()
            } catch let fehler as URLError where fehler.code == .cancelled {
                throw CancellationError()
            } catch {
                throw DiscogsFehler.keinNetz
            }
            let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
            switch code {
            case 200..<300: return daten
            case 401, 403: throw DiscogsFehler.tokenFalsch
            case 429:
                if versuch == 0 { try await Task.sleep(nanoseconds: 5_000_000_000); continue }
                throw DiscogsFehler.zuVieleAnfragen
            default: throw DiscogsFehler.server(code)
            }
        }
        throw DiscogsFehler.zuVieleAnfragen
    }
}

/// Übersetzt die JSON-Antworten von Discogs. Verzeiht fehlende Felder.
enum DiscogsLeser {
    private struct Suchantwort: Decodable { var results: [Eintrag] }
    private struct Eintrag: Decodable {
        struct Community: Decodable { var have: Int?; var want: Int? }
        var id: Int
        var title: String?
        var year: String?
        var country: String?
        var label: [String]?
        var format: [String]?
        var barcode: [String]?
        var catno: String?
        var thumb: String?
        var cover_image: String?
        var master_id: Int?
        var community: Community?

        enum CodingKeys: String, CodingKey {
            case id, title, year, country, label, format, barcode, catno, thumb, cover_image, master_id, community
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(Int.self, forKey: .id)
            title = try? c.decode(String.self, forKey: .title)
            // Das Jahr kommt mal als Text und mal als Zahl.
            year = (try? c.decode(String.self, forKey: .year)) ?? (try? c.decode(Int.self, forKey: .year)).map(String.init)
            country = try? c.decode(String.self, forKey: .country)
            label = try? c.decode([String].self, forKey: .label)
            format = try? c.decode([String].self, forKey: .format)
            barcode = try? c.decode([String].self, forKey: .barcode)
            catno = try? c.decode(String.self, forKey: .catno)
            thumb = try? c.decode(String.self, forKey: .thumb)
            cover_image = try? c.decode(String.self, forKey: .cover_image)
            master_id = try? c.decode(Int.self, forKey: .master_id)
            community = try? c.decode(Community.self, forKey: .community)
        }
    }
    private struct Preis: Decodable { var currency: String; var value: Double }
    private struct Statistik: Decodable { var lowest_price: Preis?; var num_for_sale: Int? }
    private struct Release: Decodable {
        struct Spur: Decodable { var position: String?; var title: String?; var type_: String? }
        var tracklist: [Spur]?
        var genres: [String]?
        var styles: [String]?
    }

    private static func lesen<T: Decodable>(_ typ: T.Type, _ daten: Data) throws -> T {
        do { return try JSONDecoder().decode(typ, from: daten) } catch { throw DiscogsFehler.unlesbar }
    }

    static func suche(_ daten: Data) throws -> [Pressung] {
        try lesen(Suchantwort.self, daten).results.map { e in
            let (kuenstler, titel) = aufteilen(e.title ?? "")
            return Pressung(
                id: e.id, kuenstler: kuenstler, titel: titel,
                jahr: e.year ?? "", land: e.country ?? "",
                label: e.label?.first ?? "",
                katalognummer: (e.catno ?? "").lowercased() == "none" ? "" : e.catno ?? "",
                format: (e.format ?? []).joined(separator: ", "),
                barcodes: e.barcode ?? [],
                bildKlein: e.thumb ?? "", bildGross: e.cover_image ?? "",
                besitzer: e.community?.have ?? 0, suchende: e.community?.want ?? 0,
                masterID: e.master_id.flatMap { $0 > 0 ? $0 : nil })
        }
    }

    /// "Künstler (2) - Titel" → ("Künstler", "Titel"). Die Zahl in Klammern ist
    /// eine Discogs-Eigenheit für gleichnamige Künstler.
    static func aufteilen(_ text: String) -> (String, String) {
        guard let trenner = text.range(of: " - ") else { return ("", text) }
        var k = String(text[..<trenner.lowerBound])
        k = k.replacingOccurrences(of: #" \(\d+\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "*", with: "")
        return (k.trimmingCharacters(in: .whitespaces),
                String(text[trenner.upperBound...]).trimmingCharacters(in: .whitespaces))
    }

    static func statistik(_ daten: Data) throws -> Preisinfo {
        let s = try lesen(Statistik.self, daten)
        return Preisinfo(guenstigstes: s.lowest_price?.value, angebote: s.num_for_sale ?? 0,
                         vorschlaege: [:], waehrung: s.lowest_price?.currency ?? "EUR", stand: Date())
    }

    static func vorschlaege(_ daten: Data) throws -> ([String: Double], String) {
        let v = try lesen([String: Preis].self, daten)
        return (v.mapValues { $0.value }, v.values.first?.currency ?? "EUR")
    }

    static func details(_ daten: Data) throws -> Pressungsdetails {
        let r = try lesen(Release.self, daten)
        let liste = (r.tracklist ?? [])
            .filter { ($0.type_ ?? "track") == "track" }
            .compactMap { s -> String? in
                guard let t = s.title, !t.isEmpty else { return nil }
                guard let p = s.position, !p.isEmpty else { return t }
                return "\(p) \(t)"
            }
        return Pressungsdetails(titelliste: liste, genres: (r.genres ?? []) + (r.styles ?? []))
    }
}
