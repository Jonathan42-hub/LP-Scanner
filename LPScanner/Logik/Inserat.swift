import Foundation

/// Baut den fertigen Text für ein Inserat.
struct Inserat: Hashable {
    var titel: String
    var beschreibung: String

    struct Optionen: Hashable {
        var privatverkauf = true
        var trackliste = true
    }

    static func erstelle(_ platte: Platte, plattform: Plattform, titelliste: [String], optionen: Optionen) -> Inserat {
        var text = beschreibung(platte, titelliste: titelliste, optionen: optionen)
        // Zu lang? Dann zuerst auf die Titelliste verzichten, Zustand und Hinweise bleiben.
        if let limit = plattform.textLimit, text.count > limit {
            text = beschreibung(platte, titelliste: [], optionen: optionen)
        }
        return Inserat(titel: titel(platte, limit: plattform.titelLimit), beschreibung: text)
    }

    /// Wichtigstes zuerst. Zusätze kommen nur dazu, solange sie ganz hineinpassen.
    static func titel(_ p: Platte, limit: Int) -> String {
        let r = p.pressung
        var t = r.kuenstler.isEmpty ? r.titel : "\(r.kuenstler) - \(r.titel)"
        if t.count > limit { return String(t.prefix(limit)).trimmingCharacters(in: .whitespaces) }
        for zusatz in ["LP Vinyl", r.jahr, p.zustandPlatte.kuerzel, r.katalognummer, r.land]
        where !zusatz.isEmpty && t.count + 1 + zusatz.count <= limit {
            t += " " + zusatz
        }
        return t
    }

    static func beschreibung(_ p: Platte, titelliste: [String], optionen: Optionen) -> String {
        let r = p.pressung
        var teile: [String] = ["Schallplatte: \(r.name)"]

        let daten = [("Label", r.label), ("Katalognummer", r.katalognummer), ("Jahr", r.jahr),
                     ("Land", r.land), ("Format", r.format)]
            .filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1)" }
        if !daten.isEmpty { teile.append(daten.joined(separator: "\n")) }

        teile.append("""
        Zustand Platte: \(p.zustandPlatte.kuerzel) (\(p.zustandPlatte.deutsch))
        Zustand Hülle: \(p.zustandHuelle.kuerzel) (\(p.zustandHuelle.deutsch))
        """)
        let notiz = p.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notiz.isEmpty { teile.append(notiz) }
        if optionen.trackliste, !titelliste.isEmpty {
            teile.append("Titelliste:\n" + titelliste.joined(separator: "\n"))
        }
        if optionen.privatverkauf {
            teile.append("Privatverkauf unter Ausschluss der Sachmängelhaftung. Keine Rücknahme.")
        }
        return teile.joined(separator: "\n\n")
    }
}

/// Die Texte eines Inserats in der Reihenfolge, in der man sie einfügt.
enum Einstellschritt: Int, CaseIterable, Identifiable {
    case titel, beschreibung, preis
    var id: Int { rawValue }
    var name: String {
        switch self {
        case .titel: return "Titel"
        case .beschreibung: return "Beschreibung"
        case .preis: return "Preis"
        }
    }
    var naechster: Einstellschritt? { Einstellschritt(rawValue: rawValue + 1) }
}

/// Merkt sich, welcher Text als Nächstes dran ist. App und Kurzbefehl benutzen denselben Stand.
struct Einstellablauf {
    var speicher: UserDefaults = .standard
    private static let texteName = "inseratTexte", standName = "inseratStand"

    private var texte: [String] { speicher.stringArray(forKey: Self.texteName) ?? [] }
    var schritt: Einstellschritt? { texte.isEmpty ? nil : Einstellschritt(rawValue: speicher.integer(forKey: Self.standName)) }

    /// Beginnt mit dem Titel, der dabei schon kopiert ist.
    func starten(titel: String, beschreibung: String, preis: String) {
        speicher.set([titel, beschreibung, preis], forKey: Self.texteName)
        speicher.set(0, forKey: Self.standName)
    }

    func text(_ s: Einstellschritt) -> String? {
        speicher.set(s.rawValue, forKey: Self.standName)
        return texte.indices.contains(s.rawValue) ? texte[s.rawValue] : nil
    }

    /// Nach dem Preis geht es wieder mit dem Titel los, falls man etwas verpasst hat.
    func naechsterText() -> String? {
        guard let jetzt = schritt else { return nil }
        return text(jetzt.naechster ?? .titel)
    }
}
