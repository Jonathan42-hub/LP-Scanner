#if SWIFTBROWSER
// Nur für die Vorschau im Browser. In der iPhone-App ist dieser Teil nicht enthalten.
// Alle Künstler, Titel und Preise sind erfunden.
import SwiftUI
import UIKit

struct Vorfuehrdaten: Plattendatenbank {
    static let alben: [(String, String, String, String, Double)] = [
        ("Nachtfähre", "Hafenlichter", "1979", "NF 1204", 14),
        ("The Copper Owls", "Slow Orbit", "1972", "COP 338", 185),
        ("Marlene Quast", "Kaltes Neon", "1984", "MQ 70211", 6.5),
        ("Bassline Bureau", "Office Hours", "1996", "BB 019", 32),
    ]

    static var pressungen: [Pressung] {
        alben.enumerated().flatMap { i, a in
            [("Germany", 0), ("UK", 4), ("US", 9)].enumerated().map { j, land in
                Pressung(id: (i + 1) * 100 + j, kuenstler: a.0, titel: a.1, jahr: String((Int(a.2) ?? 1980) + land.1),
                         land: land.0, label: ["Kontor Süd", "Feather Records", "Lichtspiel", "Bureau"][i],
                         katalognummer: j == 0 ? a.3 : "\(a.3)-\(j)", format: "Vinyl, LP, Album",
                         barcodes: [], bildKlein: "", bildGross: "", besitzer: 900 - j * 300, suchende: 50, masterID: i + 1)
            }
        }
    }

    func suche(text: String) async throws -> [Pressung] {
        try? await Task.sleep(nanoseconds: 500_000_000)
        let w = Set(Textabgleich.woerter(text))
        return Self.pressungen.filter { !w.isDisjoint(with: Textabgleich.woerter($0.name)) }
    }
    func suche(barcode: String) async throws -> [Pressung] { [] }
    func suche(katalognummer: String) async throws -> [Pressung] {
        Self.pressungen.filter { Textabgleich.falten($0.katalognummer).contains(Textabgleich.falten(katalognummer)) }
    }
    func preis(_ id: Int, mitVorschlaegen: Bool, nebenbei: Bool) async throws -> Preisinfo {
        try? await Task.sleep(nanoseconds: 400_000_000)
        let basis = Self.alben[id / 100 - 1].4 * [1.0, 0.8, 1.5][id % 100]
        var v: [String: Double] = [:]
        if mitVorschlaegen {
            for (z, f) in zip(Zustand.allCases, [2.4, 1.9, 1.4, 0.95, 0.6, 0.45, 0.25, 0.15]) { v[z.rawValue] = basis * f }
        }
        return Preisinfo(guenstigstes: basis, angebote: 7 + id % 13, vorschlaege: v, waehrung: "EUR", stand: Date())
    }
    func details(_ id: Int) async throws -> Pressungsdetails {
        Pressungsdetails(titelliste: ["A1 Ablegen", "A2 Kompassnadel", "B1 Gegenwind", "B2 Heimweg"], genres: ["Rock"])
    }
}

/// Gezeichnetes Fantasiecover.
struct Vorfuehrcover: View {
    var name: String
    var body: some View {
        let nr = Vorfuehrdaten.alben.firstIndex { name.hasPrefix($0.0) } ?? 0
        let farben: [(Color, Color)] = [
            (Color(red: 0.10, green: 0.22, blue: 0.36), Color(red: 0.96, green: 0.72, blue: 0.35)),
            (Color(red: 0.72, green: 0.33, blue: 0.16), Color(red: 0.98, green: 0.90, blue: 0.74)),
            (Color(red: 0.13, green: 0.10, blue: 0.20), Color(red: 0.94, green: 0.36, blue: 0.62)),
            (Color(red: 0.82, green: 0.84, blue: 0.78), Color(red: 0.12, green: 0.36, blue: 0.30)),
        ]
        let (grund, form) = farben[nr]
        GeometryReader { g in
            let s = g.size.width
            ZStack {
                grund
                switch nr {
                case 0: Rectangle().fill(form).frame(width: s, height: s * 0.05).offset(y: s * 0.12)
                    Circle().fill(form).frame(width: s * 0.3).offset(x: s * 0.2, y: -s * 0.1)
                case 1: ForEach(1..<4, id: \.self) { i in Circle().stroke(form, lineWidth: s * 0.035).frame(width: s * 0.2 * CGFloat(i)) }
                case 2: Rectangle().fill(form).frame(width: s * 0.08, height: s).rotationEffect(.degrees(28))
                default: Rectangle().fill(form).frame(width: s * 0.6, height: s * 0.34).offset(y: -s * 0.06)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(Vorfuehrdaten.alben[nr].0).font(.system(size: s * 0.1, weight: .heavy))
                    Spacer()
                    Text(Vorfuehrdaten.alben[nr].1).font(.system(size: s * 0.075, weight: .medium))
                }
                .foregroundStyle(nr == 3 ? Color.black : .white)
                .padding(s * 0.07).frame(width: s, height: s, alignment: .leading)
            }
        }
    }
}

/// Tut so, als lägen vier Platten vor der Kamera, und füttert die echte Erkennung mit deren Text.
struct Vorfuehrkamera: View {
    @ObservedObject var modell: ScannerModell
    static let plaetze = [CGRect(x: 0.14, y: 0.17, width: 0.35, height: 0.197), CGRect(x: 0.52, y: 0.18, width: 0.35, height: 0.197),
                          CGRect(x: 0.13, y: 0.40, width: 0.35, height: 0.197), CGRect(x: 0.51, y: 0.41, width: 0.35, height: 0.197)]

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color(red: 0.36, green: 0.27, blue: 0.20)
                ForEach(0..<4, id: \.self) { i in
                    let r = Verfolger.aufBildschirm(Self.plaetze[i], bild: 9.0 / 16.0, flaeche: g.size)
                    Vorfuehrcover(name: Vorfuehrdaten.alben[i].0).frame(width: r.width, height: r.height)
                        .shadow(radius: 6).position(x: r.midX, y: r.midY)
                }
            }
        }
        .ignoresSafeArea()
        .task {
            while !Task.isCancelled {
                modell.empfange(Self.bild)
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    static var bild: Bildfund {
        var texte: [GelesenerText] = []
        for (i, r) in plaetze.enumerated() {
            texte.append(GelesenerText(text: Vorfuehrdaten.alben[i].0, rahmen: CGRect(x: r.minX + 0.02, y: r.minY + 0.01, width: 0.2, height: 0.02)))
            texte.append(GelesenerText(text: Vorfuehrdaten.alben[i].1, rahmen: CGRect(x: r.minX + 0.02, y: r.maxY - 0.03, width: 0.2, height: 0.016)))
        }
        return Bildfund(cover: plaetze, texte: texte, codes: [], seitenverhaeltnis: 9.0 / 16.0)
    }
}

/// Beispielfotos für das Fotostudio. Die Bilder liegen nur in der Browser-Vorschau, nicht in der App.
enum Vorfuehrfotos {
    static var alle: [(UIImage, Aufnahmeart, Ecken?)] {
        func e(_ p: [(CGFloat, CGFloat)]) -> Ecken {
            Ecken(obenLinks: CGPoint(x: p[0].0, y: p[0].1), obenRechts: CGPoint(x: p[1].0, y: p[1].1),
                  untenRechts: CGPoint(x: p[2].0, y: p[2].1), untenLinks: CGPoint(x: p[3].0, y: p[3].1))
        }
        guard let v = UIImage(named: "vf_foto_vorne"), let h = UIImage(named: "vf_foto_hinten"), let p = UIImage(named: "vf_platte") else { return [] }
        return [(h, .rueckseite, e([(0.13, 0.23), (0.88, 0.26), (0.84, 0.735), (0.10, 0.715)])), (p, .platte, nil),
                (v, .vorderseite, e([(0.17, 0.25), (0.80, 0.215), (0.90, 0.715), (0.085, 0.735)]))]
    }
}
#endif
