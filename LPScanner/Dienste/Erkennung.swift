import Foundation

/// Vom gelesenen Text zum Treffer mit Preis.
struct Erkennung {
    let datenbank: any Plattendatenbank
    /// Vergleicht das Kamerabild mit Coverbildern. Liefert je Pressung einen Abstand (klein = ähnlich).
    var bildvergleich: (([Pressung]) async -> [Int: Double])? = nil

    /// Platten aus der eigenen Sammlung. Sie werden ohne Internetsuche sofort erkannt.
    var eigene: [Textabgleich.Profil] = []
    /// Als falsch gemeldete Platten werden nicht noch einmal vorgeschlagen.
    var abgelehnt: [Pressung] = []
    /// Meldet das Album, sobald es feststeht. Der Preis kommt kurz danach.
    var vorab: ((Treffer) async -> Void)? = nil

    /// So viele Pressungen werden für die Preisspanne abgefragt. Jede kostet eine Anfrage.
    static let stichprobe = 3

    func cover(_ zeilen: [Coverzeile]) async throws -> Treffer? {
        let gelesen = Textabgleich.Lesung(Set(zeilen.flatMap { Textabgleich.woerter($0.text) }))
        let bekannt = eigene.map { ($0.pressung, Textabgleich.passung($0, gelesen)) }.filter { $0.1 >= 0.95 && !erlaubt([$0.0]).isEmpty }.max { $0.1 < $1.1 }
        if let bekannt {
            return try await treffer(bekannt.0, aus: eigene.map(\.pressung), sicherheit: .album)
        }
        var vonKuenstler: [Pressung] = []
        // Zuerst die volle Anfrage. Findet sie nichts, laufen die Teilanfragen paarweise zugleich.
        let viel = await datenbank.auslastung() > 0.5
        // Wird es eng, nur die besten vier versuchen.
        let anfragen = Array(Textabgleich.suchanfragen(zeilen).prefix(viel ? 4 : 7))
        var i = 0
        while i < anfragen.count {
            let paket = Array(anfragen[i..<min(anfragen.count, i + (i == 0 || viel ? 1 : 2))])
            i += paket.count
            for ergebnisse in try await zugleich(paket) {
                if let bester = await bestes(ergebnisse, gelesen: gelesen) {
                    return try await treffer(bester, aus: ergebnisse, sicherheit: .album)
                }
                vonKuenstler += ergebnisse.filter { Textabgleich.kuenstlerGelesen($0, gelesen) }
            }
        }
        // Vielleicht ist es die Rückseite oder das Label mit einer Katalognummer.
        for nummer in Textabgleich.katalognummern(zeilen).prefix(2) {
            let passend = erlaubt(try await datenbank.suche(katalognummer: nummer)).filter {
                Self.kompakt($0.katalognummer) == Self.kompakt(nummer)
            }
            // Dieselbe Nummer gibt es bei verschiedenen Labels. Deshalb muss auch der Text passen,
            // außer alle Treffer sind ohnehin dasselbe Album.
            let bester = passend.max {
                Textabgleich.passung($0, gelesen) < Textabgleich.passung($1, gelesen)
            }
            guard let bester else { continue }
            let eindeutig = passend.allSatisfy { $0.gleichesAlbum(wie: bester) }
            if eindeutig || Textabgleich.passung(bester, gelesen) >= 0.4 {
                return try await treffer(bester, aus: passend, sicherheit: .pressung)
            }
        }
        if let geraten = await nachBild(vonKuenstler) {
            return try await treffer(geraten, aus: vonKuenstler, sicherheit: .vermutung)
        }
        return nil
    }

    private func zugleich(_ anfragen: [String]) async throws -> [[Pressung]] {
        guard anfragen.count > 1 else { return [erlaubt(try await datenbank.suche(text: anfragen[0]))] }
        let datenbank = self.datenbank
        async let a = datenbank.suche(text: anfragen[0])
        async let b = datenbank.suche(text: anfragen[1])
        return [erlaubt(try await a), erlaubt(try await b)]
    }

    /// Der Titel ist nicht lesbar, aber der Künstler: Dann vergleicht das iPhone das Kamerabild mit dessen Covern.
    /// Zählt nur, wenn ein Cover deutlich besser passt als alle anderen.
    private func nachBild(_ pressungen: [Pressung]) async -> Pressung? {
        guard let bildvergleich else { return nil }
        let kandidaten = Array(jeAlbum(pressungen.sorted { $0.besitzer > $1.besitzer }).prefix(8))
        guard kandidaten.count > 1 else { return nil }
        let abstaende = await bildvergleich(kandidaten)
        let rang = kandidaten.compactMap { p in abstaende[p.id].map { (p, $0) } }.sorted { $0.1 < $1.1 }
        guard rang.count > 1, rang[0].1 <= 0.75 * rang[1].1 else { return nil }
        return rang[0].0
    }

    private func jeAlbum(_ alle: [Pressung]) -> [Pressung] {
        var ergebnis: [Pressung] = []
        for p in alle where !ergebnis.contains(where: { $0.gleichesAlbum(wie: p) }) { ergebnis.append(p) }
        return ergebnis
    }

    private func erlaubt(_ alle: [Pressung]) -> [Pressung] {
        abgelehnt.isEmpty ? alle : alle.filter { p in !abgelehnt.contains { $0.gleichesAlbum(wie: p) } }
    }

    func barcode(_ code: String) async throws -> Treffer? {
        let ergebnisse = erlaubt(try await datenbank.suche(barcode: code))
        guard let bester = ergebnisse.max(by: { $0.besitzer < $1.besitzer }) else { return nil }
        return try await treffer(bester, aus: ergebnisse, sicherheit: .pressung)
    }

    func treffer(_ pressung: Pressung, aus ergebnisse: [Pressung], sicherheit: Treffer.Sicherheit) async throws -> Treffer {
        var auswahl = ergebnisse.filter { $0.gleichesAlbum(wie: pressung) }.sorted { $0.besitzer > $1.besitzer }
        if !auswahl.contains(where: { $0.id == pressung.id }) { auswahl.insert(pressung, at: 0) }

        var ergebnis = Treffer(pressung: pressung, auswahl: auswahl, sicherheit: sicherheit,
                               von: nil, bis: nil, waehrung: "EUR", preisstand: .laedt)
        await vorab?(ergebnis)

        // Die erkannte Pressung und die verbreitetsten, alle gleichzeitig abgefragt.
        // Wird viel gescannt, genügt eine. Sonst wäre das Limit von Discogs nach zehn Platten erreicht.
        let anzahl = await datenbank.auslastung() > 0.4 ? 1 : Self.stichprobe
        let proben = [pressung.id] + auswahl.map(\.id).filter { $0 != pressung.id }.prefix(anzahl - 1)
        let datenbank = self.datenbank
        let antworten = await withTaskGroup(of: Preisinfo?.self) { gruppe in
            for id in proben { gruppe.addTask { try? await datenbank.preis(id, mitVorschlaegen: false) } }
            var alle: [Preisinfo] = []
            for await info in gruppe { if let info { alle.append(info) } }
            return alle
        }
        try Task.checkCancellation()
        let mitPreis = antworten.filter { $0.guenstigstes != nil }
        ergebnis.von = mitPreis.compactMap(\.guenstigstes).min()
        ergebnis.bis = mitPreis.compactMap(\.guenstigstes).max()
        ergebnis.waehrung = mitPreis.first?.waehrung ?? "EUR"
        ergebnis.preisstand = antworten.isEmpty ? .fehler : .da
        return ergebnis
    }

    private func bestes(_ ergebnisse: [Pressung], gelesen: Textabgleich.Lesung) async -> Pressung? {
        var bewertet: [(Pressung, Double)] = []
        for p in ergebnisse {
            let w = Textabgleich.passung(p, gelesen)
            if w >= Textabgleich.mindestpassung { bewertet.append((p, w)) }
        }
        guard let spitze = bewertet.map({ $0.1 }).max() else { return nil }
        let engere = bewertet.filter { $0.1 >= spitze - 0.1 }.map { $0.0 }.sorted { $0.besitzer > $1.besitzer }
        // Bei mehreren Alben entscheidet das Coverbild, sonst die Verbreitung.
        // Pressungen desselben Albums sehen gleich aus, da wäre der Vergleich vergebens.
        let kandidaten = Array(jeAlbum(engere).prefix(4))
        if kandidaten.count > 1, let bildvergleich {
            let abstaende = await bildvergleich(kandidaten)
            if let bester = kandidaten.filter({ abstaende[$0.id] != nil }).min(by: { abstaende[$0.id]! < abstaende[$1.id]! }) {
                return bester
            }
        }
        return engere.first
    }

    private static func kompakt(_ s: String) -> String { s.uppercased().filter { $0.isLetter || $0.isNumber } }
}
