import Foundation
import Testing
@testable import LPScanner

private func pressung(_ id: Int, _ k: String, _ t: String, nr: String = "", master: Int? = nil, besitzer: Int = 1) -> Pressung {
    Pressung(id: id, kuenstler: k, titel: t, jahr: "1977", land: "Germany", label: "Test", katalognummer: nr,
             format: "Vinyl, LP", barcodes: [], bildKlein: "", bildGross: "", besitzer: besitzer, suchende: 0, masterID: master)
}
private func zeile(_ t: String, _ h: Double) -> Coverzeile { Coverzeile(text: t, hoehe: h) }

private actor Attrappe: Plattendatenbank {
    var treffer: [String: [Pressung]]; var preise: [Int: Double]; var anfragen: [String] = []
    init(_ t: [String: [Pressung]], _ p: [Int: Double] = [:]) { treffer = t; preise = p }
    func suche(text: String) async throws -> [Pressung] { anfragen.append(text); return treffer[text] ?? [] }
    func suche(barcode: String) async throws -> [Pressung] { treffer[barcode] ?? [] }
    func suche(katalognummer: String) async throws -> [Pressung] { treffer[katalognummer] ?? [] }
    func preis(_ id: Int, mitVorschlaegen: Bool, nebenbei: Bool) async throws -> Preisinfo {
        Preisinfo(guenstigstes: preise[id], angebote: 1, vorschlaege: [:], waehrung: "EUR", stand: Date())
    }
    func details(_ id: Int) async throws -> Pressungsdetails { Pressungsdetails(titelliste: [], genres: []) }
}

struct TextTests {
    @Test func faltet() {
        #expect(Textabgleich.falten("Björk – Début!") == "bjork debut")
        #expect(Textabgleich.falten("Straße & Söhne") == "strasse and sohne")
        #expect(Textabgleich.falten("Don't") == "dont")
    }
    @Test func groessteSchriftZuerst() {
        let a = Textabgleich.suchanfragen([zeile("STEREO", 0.02), zeile("Hafenlichter", 0.08), zeile("NACHTFÄHRE", 0.12), zeile("winzig klein gedruckt", 0.01)])
        #expect(a.first == "nachtfähre hafenlichter")
        #expect(Textabgleich.suchanfragen([zeile("STEREO 33", 0.1)]).isEmpty)
    }
    @Test func verzeihtLesefehler() {
        let p = pressung(1, "The Copper Owls", "Slow Orbit")
        #expect(Textabgleich.passung(p, gelesen: ["coppcr", "owls", "slow", "orbit"]) == 1)
        #expect(Textabgleich.passung(p, gelesen: ["slow", "dancing"]) < Textabgleich.mindestpassung)
        #expect(Textabgleich.passung(pressung(2, "Various", "Disco Fieber"), gelesen: ["disco", "fieber"]) >= Textabgleich.mindestpassung)
    }
    @Test func abstand() {
        #expect(Textabgleich.abstand("", "abc") == 3)
        #expect(Textabgleich.abstand("rumours", "rurnours") == 2)
    }
    @Test func katalognummern() {
        let k = Textabgleich.katalognummern([zeile("SHVL 804", 0.02), zeile("1C 064-04 243", 0.02), zeile("1977", 0.02), zeile("4006381333931", 0.02), zeile("Seite 1", 0.02)])
        #expect(k == ["SHVL 804", "1C 064-04 243"])
    }
    @Test func barcodes() {
        #expect(Textabgleich.barcodeVarianten("0075678164323") == ["075678164323", "0075678164323"])
        #expect(Textabgleich.barcodeVarianten("4006381333931") == ["4006381333931"])
        #expect(Textabgleich.barcodeVarianten("123").isEmpty)
    }
}

struct GeldTests {
    @Test func preisfarben() {
        let g = Preisgrenzen()
        #expect(g.stufe(nil) == .klein && g.stufe(9.99) == .klein)
        #expect(g.stufe(10) == .mittel && g.stufe(39.99) == .mittel && g.stufe(40) == .hoch)
        #expect(g.stufe(99.99) == .hoch && g.stufe(100) == .spitze)
        #expect(Preisgrenzen(gelb: 5, rot: 20).stufe(20) == .hoch)
    }
    @Test func zeigen() {
        #expect(Geld.text(1234.5) == "1.234,50 €")
        #expect(Geld.text(1234567.5) == "1.234.567,50 €")
        #expect(Geld.text(-3.05) == "−3,05 €")
        #expect(Geld.kurz(6.5) == "6,50")
        #expect(Geld.kurz(1849.6, "EUR") == "1.850 €")
    }
    @Test func lesen() {
        #expect(Geld.lesen("12,50") == 12.5)
        #expect(Geld.lesen("12.50") == 12.5)
        #expect(Geld.lesen("1.250,00") == 1250)
        #expect(Geld.lesen("1.250") == 1250)
        #expect(Geld.lesen("") == nil)
        #expect(Geld.lesen(Geld.eingabe(1234.5)) == 1234.5)
    }
}

struct DiscogsTests {
    @Test func namenAufteilen() {
        #expect(DiscogsLeser.aufteilen("Nena (2) - Titel - Teil 2").0 == "Nena")
        #expect(DiscogsLeser.aufteilen("Nena (2) - Titel - Teil 2").1 == "Titel - Teil 2")
        #expect(DiscogsLeser.aufteilen("Ohne Trenner").1 == "Ohne Trenner")
    }
    @Test func sucheLesen() throws {
        let json = #"{"results":[{"id":5,"title":"A* - B","year":"1980","country":"UK","label":["L","M"],"format":["Vinyl","LP"],"barcode":["1 2"],"catno":"none","master_id":0,"community":{"have":3,"want":4},"thumb":"t"},{"id":6,"title":"C - D","year":1981}]}"#
        let r = try DiscogsLeser.suche(Data(json.utf8))
        #expect(r.count == 2)
        #expect(r[0].kuenstler == "A" && r[0].katalognummer == "" && r[0].masterID == nil && r[0].besitzer == 3)
        #expect(r[1].jahr == "1981")
    }
    @Test func preiseLesen() throws {
        let leer = try DiscogsLeser.statistik(Data(#"{"num_for_sale":null,"lowest_price":null,"blocked_from_sale":false}"#.utf8))
        #expect(leer.guenstigstes == nil && leer.angebote == 0)
        let s = try DiscogsLeser.statistik(Data(#"{"num_for_sale":26,"lowest_price":{"currency":"EUR","value":2.09}}"#.utf8))
        #expect(s.guenstigstes == 2.09)
        let (v, w) = try DiscogsLeser.vorschlaege(Data(#"{"Very Good Plus (VG+)":{"currency":"EUR","value":12.5}}"#.utf8))
        #expect(v[Zustand.vgPlus.rawValue] == 12.5 && w == "EUR")
        #expect(try DiscogsLeser.vorschlaege(Data("{}".utf8)).0.isEmpty)
        #expect(throws: DiscogsFehler.unlesbar) { try DiscogsLeser.suche(Data("<html>".utf8)) }
    }
    @Test func titellisteLesen() throws {
        let d = try DiscogsLeser.details(Data(#"{"tracklist":[{"position":"","type_":"heading","title":"Seite A"},{"position":"A1","type_":"track","title":"Eins"}],"genres":["Rock"]}"#.utf8))
        #expect(d.titelliste == ["A1 Eins"])
    }
}

struct ErkennungTests {
    @Test func coverMitPreisspanne() async throws {
        let a = pressung(1, "Nachtfähre", "Hafenlichter", master: 9, besitzer: 5), b = pressung(2, "Nachtfähre", "Hafenlichter", master: 9, besitzer: 50)
        let db = Attrappe(["nachtfähre hafenlichter": [pressung(3, "Andere", "Band"), a, b]], [1: 40, 2: 10])
        let t = try await Erkennung(datenbank: db).cover([zeile("NACHTFÄHRE", 0.1), zeile("Hafenlichter", 0.08)])
        #expect(t?.pressung.id == 2)
        #expect(t?.sicherheit == .album && t?.auswahl.count == 2)
        #expect(t?.schild == "10–40 €")
    }
    @Test func falscherTrefferWirdVerworfen() async throws {
        let db = Attrappe(["nachtfähre": [pressung(3, "Andere", "Band")]])
        #expect(try await Erkennung(datenbank: db).cover([zeile("NACHTFÄHRE", 0.1)]) == nil)
    }
    @Test func bildEntscheidet() async throws {
        let a = pressung(1, "X-Ray", "Demo Album", master: 1, besitzer: 5), b = pressung(2, "X-Ray", "Demo Album", master: 2, besitzer: 50)
        var e = Erkennung(datenbank: Attrappe(["ray demo album": [a, b]]))
        e.bildvergleich = { _ in [1: 0.2, 2: 0.9] }
        #expect(try await e.cover([zeile("X-Ray", 0.1), zeile("Demo Album", 0.09)])?.pressung.id == 1)
    }
    @Test func katalognummerUndBarcode() async throws {
        let p = pressung(7, "K", "T", nr: "SHVL-804")
        let db = Attrappe(["SHVL 804": [p], "4006381333931": [p]], [7: 20])
        #expect(try await Erkennung(datenbank: db).cover([zeile("SHVL 804", 0.02)])?.sicherheit == .pressung)
        #expect(try await Erkennung(datenbank: db).barcode("4006381333931")?.schild == "ab 20 €")
        #expect(try await Erkennung(datenbank: db).barcode("4006381333932") == nil)
    }
}

struct TempoTests {
    @Test func eigenePlatteOhneSuche() async throws {
        let db = Attrappe([:], [4: 12])
        var e = Erkennung(datenbank: db)
        e.eigene = [.init(pressung(4, "Nachtfähre", "Hafenlichter"))]
        let t = try await e.cover([zeile("NACHTFÄHRE", 0.1), zeile("Hafenlichter", 0.08)])
        #expect(t?.pressung.id == 4 && t?.von == 12)
        #expect(await db.anfragen.isEmpty)
    }
    @Test func albumKommtVorDemPreis() async throws {
        actor Merker { var staende: [Treffer.Preisstand] = []; func dazu(_ t: Treffer) { staende.append(t.preisstand) } }
        let m = Merker()
        var e = Erkennung(datenbank: Attrappe(["4006381333931": [pressung(7, "K", "T")]], [7: 20]))
        e.vorab = { await m.dazu($0) }
        let t = try await e.barcode("4006381333931")
        #expect(await m.staende == [.laedt])
        #expect(t?.preisstand == .da && t?.schild == "ab 20 €")
    }
    @Test func speicherWirftAltesWeg() throws {
        var s = Discogs.Speicher()
        let jetzt = Date()
        s.suchen["neu"] = .init(stand: jetzt, treffer: [pressung(1, "K", "T")])
        s.suchen["alt"] = .init(stand: jetzt.addingTimeInterval(-7 * 3600), treffer: [])
        s.preise[5] = Preisinfo(guenstigstes: 3, angebote: 1, vorschlaege: [:], waehrung: "EUR", stand: jetzt)
        s = try JSONDecoder().decode(Discogs.Speicher.self, from: JSONEncoder().encode(s))
        s.aufraeumen(jetzt)
        #expect(Array(s.suchen.keys) == ["neu"] && s.preise[5]?.guenstigstes == 3)
    }
    @Test func netzfehlerIstKeinFehlendesAngebot() async throws {
        struct Kaputt: Plattendatenbank {
            func suche(text: String) async throws -> [Pressung] { [] }
            func suche(barcode: String) async throws -> [Pressung] { [pressung(1, "K", "T")] }
            func suche(katalognummer: String) async throws -> [Pressung] { [] }
            func preis(_ id: Int, mitVorschlaegen: Bool, nebenbei: Bool) async throws -> Preisinfo { throw DiscogsFehler.keinNetz }
            func details(_ id: Int) async throws -> Pressungsdetails { throw DiscogsFehler.keinNetz }
        }
        #expect(try await Erkennung(datenbank: Kaputt()).barcode("4006381333931")?.schild == "Preis fehlt")
    }
    @Test func sichererTextGenuegtEinmal() {
        let r = CGRect(x: 0.1, y: 0.3, width: 0.5, height: 0.28)
        let text = GelesenerText(text: "Hafenlichter", rahmen: CGRect(x: 0.2, y: 0.4, width: 0.2, height: 0.03), sicher: true)
        var v = Verfolger()
        #expect(v.textbereich(jetzt: 0) == nil)
        v.verarbeite(Bildfund(cover: [r], texte: [text], codes: [], seitenverhaeltnis: 0.5625), jetzt: 0)
        v.verarbeite(Bildfund(cover: [r], texte: [], codes: [], seitenverhaeltnis: 0.5625), jetzt: 0.06)
        #expect(v.bereit(jetzt: 0.06).count == 1)
        #expect(v.textbereich(jetzt: 0.06).map { $0.union(r) == $0 && $0.width < 0.6 } == true)
        #expect(v.textbereich(jetzt: 20) == nil)
        v.startet(v.spuren[0].id)
        #expect(v.textbereich(jetzt: 0.06) == nil)
    }
}

struct RobustheitTests {
    @Test func einLesefehlerStoertNicht() async throws {
        let p = pressung(1, "Nachtfähre", "Hafenlichter im Nebel", master: 1)
        // In der vollen Anfrage steckt ein Fehler, in der zweiten Zeile nicht.
        let db = Attrappe(["hafenlichter im nebel": [p]], [1: 5])
        let t = try await Erkennung(datenbank: db).cover([zeile("NACHTFAHRF", 0.1), zeile("Hafenlichter im Nebel", 0.08)])
        #expect(t?.pressung.id == 1)
    }
    @Test func verwechselbareBuchstaben() {
        #expect(Textabgleich.geruest("wail") == Textabgleich.geruest("wall"))
        #expect(Textabgleich.geruest("rurnours") == Textabgleich.geruest("rumours"))
        #expect(Textabgleich.geruest("wall") != Textabgleich.geruest("well"))
        #expect(Textabgleich.repariert("invisi6le") == "invisible")
        for w in ["1984", "1st", "12th", "u2", "3000", "mp3"] { #expect(Textabgleich.repariert(w) == w) }
    }
    @Test func aufdruckeZaehlenNicht() {
        #expect(Textabgleich.suchanfragen([zeile("CBS", 0.09), zeile("12,- DM", 0.08), zeile("Kaltes Neon", 0.07), zeile("Including the hit single", 0.06)]) == ["kaltes neon", "kaltes", "neon"])
        #expect(Textabgleich.suchanfragen([zeile("1984", 0.1), zeile("Like A Virgin", 0.09)]).first == "1984 like virgin")
    }
    @Test func sparsamBeiVielBetrieb() async throws {
        actor Voll: Plattendatenbank {
            var preise = 0
            let last: Double
            init(_ l: Double) { last = l }
            func suche(text: String) async throws -> [Pressung] { (1...5).map { pressung($0, "Kaltes", "Neon", master: 1) } }
            func suche(barcode: String) async throws -> [Pressung] { [] }
            func suche(katalognummer: String) async throws -> [Pressung] { [] }
            func preis(_ id: Int, mitVorschlaegen: Bool, nebenbei: Bool) async throws -> Preisinfo { preise += 1; return Preisinfo(guenstigstes: 1, angebote: 1, vorschlaege: [:], waehrung: "EUR", stand: Date()) }
            func details(_ id: Int) async throws -> Pressungsdetails { Pressungsdetails(titelliste: [], genres: []) }
            func auslastung() async -> Double { last }
        }
        let ruhig = Voll(0.1), voll = Voll(0.8)
        _ = try await Erkennung(datenbank: ruhig).cover([zeile("Kaltes Neon", 0.1)])
        _ = try await Erkennung(datenbank: voll).cover([zeile("Kaltes Neon", 0.1)])
        #expect(await ruhig.preise == 3)
        #expect(await voll.preise == 1)
    }
}

struct OptimierungTests {
    @Test func nurKuenstlerGenuegtNicht() {
        let p = pressung(1, "Nachtfähre", "Hafenlichter")
        #expect(Textabgleich.passung(p, gelesen: ["nachtfahre"]) < Textabgleich.mindestpassung)
        #expect(Textabgleich.kuenstlerGelesen(p, .init(["nachtfahre"])))
    }
    @Test func raetNurBeiDeutlichemBild() async throws {
        let a = pressung(1, "Nachtfähre", "Hafenlichter", master: 1), b = pressung(2, "Nachtfähre", "Ebbe", master: 2)
        var e = Erkennung(datenbank: Attrappe(["nachtfähre": [a, b]], [2: 9]))
        e.bildvergleich = { _ in [1: 0.9, 2: 0.3] }
        let t = try await e.cover([zeile("NACHTFÄHRE", 0.1)])
        #expect(t?.pressung.id == 2 && t?.sicherheit == .vermutung && t?.schild == "ab 9,00 € ?")
        e.bildvergleich = { _ in [1: 0.5, 2: 0.45] }
        #expect(try await e.cover([zeile("NACHTFÄHRE", 0.1)]) == nil)
    }
    @Test func abgelehntesKommtNichtWieder() async throws {
        let a = pressung(1, "K", "Demo Album", master: 1, besitzer: 9), b = pressung(2, "K", "Demo Album", master: 2)
        var e = Erkennung(datenbank: Attrappe(["demo album": [a, b]]))
        #expect(try await e.cover([zeile("Demo Album K", 0.1)])?.pressung.id == 1)
        e.abgelehnt = [a]
        #expect(try await e.cover([zeile("Demo Album K", 0.1)])?.pressung.id == 2)
    }
    @Test func ausschnittUmrechnen() {
        let r = Verfolger.ausAusschnitt(CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5), CGRect(x: 0.2, y: 0.4, width: 0.4, height: 0.2))
        #expect(abs(r.minX - 0.4) < 1e-9 && abs(r.minY - 0.5) < 1e-9 && abs(r.maxX - 0.6) < 1e-9 && abs(r.maxY - 0.6) < 1e-9)
    }
    @Test func alteSammlungBleibtLesbar() throws {
        let nur = try JSONEncoder().encode(["pressung": pressung(1, "K", "T")])
        let p = try JSONDecoder().decode(Platte.self, from: nur)
        #expect(p.pressung.id == 1 && p.zustandPlatte == .vgPlus && p.notiz.isEmpty)
    }
}

struct FotoTests {
    @Test func eckenPruefen() {
        #expect(Ecken.standard.gueltig)
        var e = Ecken.standard
        (e.obenLinks, e.obenRechts) = (e.obenRechts, e.obenLinks)
        #expect(!e.gueltig)
        e = .standard
        e.untenRechts = CGPoint(x: 0.3, y: 0.35)
        #expect(!e.gueltig)
        #expect(!Ecken(rahmen: CGRect(x: 0.5, y: 0.5, width: 0.05, height: 0.05)).gueltig)
    }
    @Test func coverWirdQuadratisch() {
        let schraeg = Ecken(obenLinks: CGPoint(x: 0.2, y: 0.25), obenRechts: CGPoint(x: 0.8, y: 0.27), untenRechts: CGPoint(x: 0.86, y: 0.75), untenLinks: CGPoint(x: 0.14, y: 0.74))
        let z = schraeg.zielgroesse(bild: CGSize(width: 1950, height: 2600))
        #expect(z.width == z.height && z.width <= 1600 && z.width > 1000)
        let doppelt = Ecken(rahmen: CGRect(x: 0, y: 0, width: 1, height: 0.375)).zielgroesse(bild: CGSize(width: 1950, height: 2600))
        #expect(abs(doppelt.width / doppelt.height - 2) < 0.01)
    }
    @Test func lageAufHintergrund() {
        let q = Fotolage.mittig(CGSize(width: 500, height: 500), in: CGSize(width: 1500, height: 2000))
        #expect(q.width == 1200 && q.midX == 750 && q.midY == 1000)
        let f = Fotolage.fuellend(CGSize(width: 1500, height: 2000), in: CGSize(width: 1000, height: 1000))
        #expect(f.width == 1000 && f.height > 1000 && abs(f.midY - 500) < 0.001)
    }
    @Test func loestNurEinmalAus() {
        var w = Ruhewaechter()
        let a = Ecken.standard, b = Ecken(rahmen: CGRect(x: 0.3, y: 0.4, width: 0.5, height: 0.4))
        #expect(w.pruefe(a, jetzt: 0) == 0)
        #expect(w.pruefe(a, jetzt: 0.5) < 1)
        #expect(w.pruefe(a, jetzt: 1) == 1)
        w.ausgeloest()
        #expect(w.pruefe(a, jetzt: 3) == 0 && w.pruefe(a, jetzt: 6) == 0)
        #expect(w.pruefe(b, jetzt: 7) == 0)
        #expect(w.pruefe(b, jetzt: 8) == 1)
        w.ausgeloest()
        _ = w.pruefe(nil, jetzt: 9)
        _ = w.pruefe(b, jetzt: 10)
        #expect(w.pruefe(b, jetzt: 11) == 1)
    }
    @Test func reihenfolge() {
        #expect(Aufnahmeart.vorschlag(nach: []) == .vorderseite)
        #expect(Aufnahmeart.vorschlag(nach: [.vorderseite, .platte]) == .rueckseite)
        #expect(Aufnahmeart.vorschlag(nach: [.vorderseite, .rueckseite, .platte]) == .schaden)
        #expect(Set(Hintergrund.allCases.map(\.name)).count == Hintergrund.allCases.count)
    }
}

struct VerfolgerTests {
    let links = CGRect(x: 0.05, y: 0.3, width: 0.4, height: 0.22), rechts = CGRect(x: 0.52, y: 0.3, width: 0.4, height: 0.22)
    func fund(_ c: [CGRect], _ t: [(String, CGRect)] = []) -> Bildfund {
        Bildfund(cover: c, texte: t.map { GelesenerText(text: $0.0, rahmen: CGRect(x: $0.1.midX, y: $0.1.midY, width: 0.1, height: 0.02)) }, codes: [], seitenverhaeltnis: 9.0 / 16)
    }
    @Test func textLandetBeimRichtigenCover() {
        var v = Verfolger()
        for i in 0..<4 { v.verarbeite(fund([links, rechts], [("Hafenlichter", links), ("Kaltes Neon", rechts)]), jetzt: Double(i) * 0.25) }
        #expect(v.spuren.count == 2)
        #expect(v.bereit(jetzt: 1).count == 2)
        #expect(v.spuren.first { $0.rahmen.midX < 0.5 }?.sichereWoerter == ["hafenlichter"])
    }
    @Test func spurBleibtBeiBewegungUndVergisst() {
        var v = Verfolger()
        v.verarbeite(fund([links]), jetzt: 0)
        let id = v.spuren[0].id
        v.verarbeite(fund([links.offsetBy(dx: 0.04, dy: 0.02)]), jetzt: 0.25)
        #expect(v.spuren.map(\.id) == [id])
        v.verarbeite(fund([]), jetzt: 3)
        #expect(v.spuren.isEmpty)
    }
    @Test func neuePlatteAnGleicherStelle() {
        var v = Verfolger()
        for i in 0..<4 { v.verarbeite(fund([links], [("Hafenlichter", links)]), jetzt: Double(i) * 0.25) }
        let id = v.spuren[0].id
        v.startet(id)
        for i in 4..<9 { v.verarbeite(fund([links], [("Kaltes Neon", links)]), jetzt: Double(i) * 0.25) }
        #expect(v.spuren.count == 1 && v.spuren[0].id != id)
    }
    @Test func gibtNachDreiVersuchenAuf() {
        var v = Verfolger()
        for i in 0..<4 { v.verarbeite(fund([links], [("Hafenlichter", links)]), jetzt: Double(i) * 0.25) }
        let id = v.spuren[0].id
        for _ in 0..<3 { v.startet(id); v.erfolglos(id, jetzt: 0) }
        if case .unbekannt = v.spuren[0].status {} else { Issue.record("sollte unbekannt sein") }
    }
    @Test func mitteOhneRechteck() {
        var v = Verfolger()
        v.verarbeite(fund([], [("Hafenlichter", CGRect(x: 0.4, y: 0.45, width: 0.1, height: 0.1))]), jetzt: 10)
        #expect(v.spuren.count == 1 && v.spuren[0].istMitte)
    }
    @Test func verschachtelt() {
        let innen = links.insetBy(dx: 0.08, dy: 0.05)
        #expect(Verfolger.ohneVerschachtelte([innen, links]) == [links])
        let kiste = CGRect(x: 0.03, y: 0.28, width: 0.92, height: 0.27)
        #expect(Set(Verfolger.ohneVerschachtelte([kiste, links, rechts]).map(\.minX)) == [links.minX, rechts.minX])
    }
    @Test func bildschirmlage() {
        let r = Verfolger.aufBildschirm(CGRect(x: 0, y: 0, width: 1, height: 1), bild: 9.0 / 16, flaeche: CGSize(width: 393, height: 852))
        #expect(abs(r.midX - 196.5) < 0.01 && abs(r.height - 852) < 0.01 && r.width > 393)
    }
}

@MainActor struct SammlungTests {
    func ordner() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    @Test func speichertUndLaedt() throws {
        let o = try ordner()
        let s = Sammlung(ordner: o)
        var p = Platte(pressung: pressung(1, "K", "T")); p.bezahlt = 5
        p.preis = Preisinfo(guenstigstes: 20, angebote: 1, vorschlaege: [Zustand.vgPlus.rawValue: 30], waehrung: "EUR", stand: Date())
        s.sichern(p); s.sichern(p); s.sofortSchreiben()
        #expect(s.speicherfehler == nil)
        let neu = Sammlung(ordner: o)
        #expect(neu.platten.count == 1 && neu.gesamtwert == 30 && neu.platten[0].gewinn == 25)
        #expect(neu.enthaelt(pressung(2, "k", "t")))
        let sicherung = try Data(contentsOf: #require(neu.sicherungsdatei()))
        neu.entfernen(p.id)
        #expect(try neu.wiederherstellen(sicherung) == 1)
        #expect(try neu.wiederherstellen(sicherung) == 0)
    }
    @Test func vintedLimit() {
        let p = Platte(pressung: pressung(1, "K", "T"))
        let lang = (1...200).map { "A\($0) Ein ziemlich langer Titel" }
        let v = Inserat.erstelle(p, plattform: .vinted, titelliste: lang, optionen: .init()).beschreibung
        #expect(v.count <= 2000 && v.contains("Zustand Platte") && !v.contains("A1 "))
        #expect(Inserat.erstelle(p, plattform: .ebay, titelliste: lang, optionen: .init()).beschreibung.contains("A200"))
        #expect(Einstellschritt.titel.naechster == .beschreibung && Einstellschritt.preis.naechster == nil)
    }
    @Test func ablaufFuerKurzbefehl() throws {
        let name = "test-\(UUID().uuidString)"
        let a = Einstellablauf(speicher: try #require(UserDefaults(suiteName: name)))
        #expect(a.naechsterText() == nil)
        a.starten(titel: "T", beschreibung: "B", preis: "12,00")
        #expect(a.schritt == .titel)
        #expect(a.naechsterText() == "B")
        #expect(a.naechsterText() == "12,00")
        #expect(a.naechsterText() == "T")
        #expect(a.text(.preis) == "12,00" && a.schritt == .preis)
    }
    @Test func nachschlagelisteWieVergleich() throws {
        let s = Sammlung(ordner: try ordner())
        let alle = [pressung(1, "A", "X", master: 1), pressung(2, "B", "Y"), pressung(3, "C", "Z", master: 3)]
        alle.forEach { s.sichern(Platte(pressung: $0)) }
        for p in [pressung(9, "A", "X"), pressung(9, "a", "x", master: 2), pressung(9, "b", "y", master: 7), pressung(9, "Q", "Q", master: 3), pressung(9, "Q", "Q")] {
            #expect(s.enthaelt(p) == alle.contains { $0.gleichesAlbum(wie: p) })
        }
    }
    @Test func scannerModell() async throws {
        let a = pressung(1, "Nachtfähre", "Hafenlichter", master: 1, besitzer: 9), b = pressung(2, "Nachtfähre", "Hafenlichter", master: 2)
        let m = ScannerModell()
        m.verbinde(Attrappe(["nachtfähre hafenlichter": [a, b]], [1: 30, 2: 5]))
        let r = CGRect(x: 0.1, y: 0.3, width: 0.5, height: 0.28)
        let texte = [GelesenerText(text: "NACHTFÄHRE", rahmen: CGRect(x: 0.2, y: 0.35, width: 0.2, height: 0.04), sicher: true),
                     GelesenerText(text: "Hafenlichter", rahmen: CGRect(x: 0.2, y: 0.5, width: 0.2, height: 0.03), sicher: true)]
        func bilder() async throws {
            for _ in 0..<8 {
                m.empfange(Bildfund(cover: [r], texte: texte, codes: [], seitenverhaeltnis: 0.5625))
                try await Task.sleep(nanoseconds: 30_000_000)
            }
        }
        try await bilder()
        #expect(m.funde.map(\.treffer.id) == [1] && m.funde.first?.treffer.schild == "ab 30 €" && m.neueFunde == 1)
        m.verwerfen(a)
        #expect(m.funde.isEmpty)
        try await bilder()
        #expect(m.funde.map(\.treffer.id) == [2])
    }
    @Test func csv() { #expect(Sammlung.csvFeld("=1+\"1\"") == "\"'=1+\"\"1\"\"\"") }
    @Test func inseratHaeltLimitEin() {
        let p = Platte(pressung: pressung(1, String(repeating: "Langer Name ", count: 8), "T", nr: "X 1"))
        for f in Plattform.allCases { #expect(Inserat.titel(p, limit: f.titelLimit).count <= f.titelLimit) }
        let kurz = Platte(pressung: pressung(1, "Nachtfähre", "Hafenlichter", nr: "NF 1"))
        #expect(Inserat.titel(kurz, limit: 80) == "Nachtfähre - Hafenlichter LP Vinyl 1977 VG+ NF 1 Germany")
        #expect(!Inserat.beschreibung(kurz, titelliste: ["A1 X"], optionen: .init(privatverkauf: false, trackliste: false)).contains("A1 X"))
    }
}
