import SwiftUI

/// Die eigene Plattensammlung, gespeichert als JSON-Datei auf dem iPhone.
@MainActor
final class Sammlung: ObservableObject {
    @Published private(set) var platten: [Platte] = [] {
        didSet {
            // Beim Tippen einer Notiz ändert sich keine Pressung, dann bleibt die Liste gültig.
            if platten.count != oldValue.count || zip(platten, oldValue).contains(where: { $0.pressung.id != $1.pressung.id }) {
                kennungen = Kennungen(platten)
                stand += 1
            }
        }
    }
    /// Zählt hoch, wenn Platten dazukommen, gehen oder die Pressung wechselt.
    @Published private(set) var stand = 0
    private var kennungen = Kennungen([])
    private var schreibauftrag: Task<Void, Never>?
    @Published var speicherfehler: String?
    private let datei: URL

    init(ordner: URL? = nil) {
        let ziel = ordner ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        datei = ziel.appendingPathComponent("Sammlung.json")
        if let daten = try? Data(contentsOf: datei) {
            do {
                platten = try Self.leser.decode([Platte].self, from: daten)
                kennungen = Kennungen(platten)
            } catch {
                // Nie überschreiben, was sich nicht lesen lässt.
                try? daten.write(to: ziel.appendingPathComponent("Sammlung-defekt.json"))
                speicherfehler = "Deine Sammlung ließ sich nicht lesen. Eine Kopie liegt als „Sammlung-defekt.json“ in der Dateien-App."
            }
        }
    }

    private static let leser: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
    fileprivate nonisolated static let schreiber: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e
    }()

    var gesamtwert: Double { platten.filter { $0.verkauftFuer == nil }.compactMap(\.wert).reduce(0, +) }
    var bezahlt: Double { platten.compactMap(\.bezahlt).reduce(0, +) }
    var ohnePreis: Int { platten.filter { $0.verkauftFuer == nil && $0.wert == nil }.count }

    func enthaelt(_ pressung: Pressung) -> Bool { kennungen.enthaelt(pressung) }

    /// Nachschlageliste, damit auch bei tausend Platten nichts ruckelt.
    private struct Kennungen {
        var master = Set<Int>(), namen = Set<String>(), namenOhneMaster = Set<String>()

        init(_ platten: [Platte]) {
            for p in platten.map(\.pressung) {
                let name = Textabgleich.falten(p.name)
                namen.insert(name)
                if let m = p.masterID { master.insert(m) } else { namenOhneMaster.insert(name) }
            }
        }

        func enthaelt(_ p: Pressung) -> Bool {
            let name = Textabgleich.falten(p.name)
            guard let m = p.masterID else { return namen.contains(name) }
            return master.contains(m) || namenOhneMaster.contains(name)
        }
    }
    func platte(_ id: UUID) -> Platte? { platten.first { $0.id == id } }

    /// Fügt hinzu oder ersetzt den vorhandenen Eintrag.
    func sichern(_ platte: Platte) {
        if let i = platten.firstIndex(where: { $0.id == platte.id }) { platten[i] = platte } else { platten.insert(platte, at: 0) }
        schreiben()
    }

    func entfernen(_ id: UUID) {
        platten.removeAll { $0.id == id }
        schreiben()
    }

    /// Beim Tippen ändert sich ständig etwas. Geschrieben wird deshalb gesammelt, höchstens alle 0,4 Sekunden.
    private func schreiben() {
        nummer += 1
        guard schreibauftrag == nil else { return }
        schreibauftrag = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self else { return }
            self.schreibauftrag = nil
            // Umwandeln und Schreiben laufen im Hintergrund, damit bei großen Sammlungen nichts ruckelt.
            let (kopie, nr, ziel, ablage) = (self.platten, self.nummer, self.datei, self.ablage)
            let fehler = await Task.detached(priority: .utility) { ablage.schreibe(kopie, nummer: nr, nach: ziel) }.value
            if let fehler { self.speicherfehler = fehler }
        }
    }

    /// Schreibt immer nur vorwärts: Ein älterer Stand überschreibt nie einen neueren.
    private final class Ablage: @unchecked Sendable {
        private let sperre = NSLock()
        private var geschrieben = 0

        func schreibe(_ platten: [Platte], nummer: Int, nach datei: URL) -> String? {
            sperre.lock()
            defer { sperre.unlock() }
            guard nummer > geschrieben else { return nil }
            do {
                try Sammlung.schreiber.encode(platten).write(to: datei, options: .atomic)
                geschrieben = nummer
                return nil
            } catch {
                return "Die Sammlung konnte nicht gespeichert werden: \(error.localizedDescription)"
            }
        }
    }
    private let ablage = Ablage()
    private var nummer = 0

    /// Beim Verlassen der App aufgerufen, damit nichts verloren geht. Kehrt erst zurück, wenn alles geschrieben ist.
    func sofortSchreiben() {
        schreibauftrag?.cancel()
        schreibauftrag = nil
        if let fehler = ablage.schreibe(platten, nummer: nummer, nach: datei) { speicherfehler = fehler }
    }

    // MARK: Sichern und Wiederherstellen

    func sicherungsdatei() -> URL? {
        guard let daten = try? Self.schreiber.encode(platten) else { return nil }
        return ablegen(daten, "LP-Sammlung-Sicherung.json")
    }

    func tabelle() -> URL? {
        var zeilen = ["Künstler;Titel;Jahr;Land;Label;Katalognummer;Zustand Platte;Zustand Hülle;Bezahlt;Richtwert;Verkauft für"]
        for p in platten {
            let r = p.pressung
            zeilen.append([r.kuenstler, r.titel, r.jahr, r.land, r.label, r.katalognummer,
                           p.zustandPlatte.kuerzel, p.zustandHuelle.kuerzel,
                           Geld.eingabe(p.bezahlt), Geld.eingabe(p.wert), Geld.eingabe(p.verkauftFuer)]
                .map(Self.csvFeld).joined(separator: ";"))
        }
        // Das unsichtbare Zeichen am Anfang sagt Excel, dass Umlaute als UTF-8 kommen.
        return ablegen(Data(("\u{FEFF}" + zeilen.joined(separator: "\r\n")).utf8), "LP-Sammlung.csv")
    }

    /// Titel wie "=1+1" soll Excel als Text zeigen und nicht ausrechnen.
    static func csvFeld(_ s: String) -> String {
        var t = s
        if let c = t.first, "=+-@".contains(c) { t = "'" + t }
        return "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Ergänzt die Sammlung um alles aus der Sicherung, das noch fehlt.
    func wiederherstellen(_ daten: Data) throws -> Int {
        let neu = try Self.leser.decode([Platte].self, from: daten)
        let vorhanden = Set(platten.map(\.id))
        let fehlend = neu.filter { !vorhanden.contains($0.id) }
        platten = (platten + fehlend).sorted { $0.hinzugefuegt > $1.hinzugefuegt }
        schreiben()
        return fehlend.count
    }

    private func ablegen(_ daten: Data, _ name: String) -> URL? {
        let ziel = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try daten.write(to: ziel, options: .atomic); return ziel } catch { return nil }
    }
}
