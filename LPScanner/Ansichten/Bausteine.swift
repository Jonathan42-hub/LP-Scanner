import SwiftUI

enum Farbe {
    static let akzent = Color("AccentColor")
}

extension Preisstufe {
    var grund: Color {
        switch self {
        case .klein: return Color(uiColor: .systemGray5)
        case .mittel: return .yellow
        case .hoch: return .red
        case .spitze: return .purple
        }
    }
    var schrift: Color {
        switch self {
        case .klein: return .primary
        case .mittel: return .black
        case .hoch, .spitze: return .white
        }
    }
    /// Farbe für Rahmen im Kamerabild.
    var rahmen: Color { self == .klein ? .white.opacity(0.7) : grund }
    var auffaellig: Bool { self == .hoch || self == .spitze }
}

/// Preis als farbige Kapsel.
struct Etikett: View {
    var text: String
    var stufe = Preisstufe.mittel
    var groesse: CGFloat = 15

    var body: some View {
        Text(text)
            .font(.system(size: groesse, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(stufe.schrift)
            .padding(.horizontal, groesse * 0.7)
            .padding(.vertical, groesse * 0.32)
            .background(stufe.grund, in: Capsule())
    }
}

extension View {
    /// Apples „Liquid Glass“ ab iOS 26, davor das gewohnte Milchglas.
    /// Dunkel getönt, damit weiße Schrift über jedem Kamerabild lesbar bleibt.
    @ViewBuilder func glas<S: Shape>(_ form: S) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(.black.opacity(0.45)), in: form)
        } else {
            background(.black.opacity(0.4), in: form).background(.ultraThinMaterial, in: form)
        }
    }

    func grosserKnopf() -> some View {
        self.controlSize(.large).buttonBorderShape(.capsule).fontWeight(.semibold)
    }
}

/// Farbiges Symbol wie in den iPhone-Einstellungen.
struct Symbolkachel: View {
    var symbol: String
    var farbe: Color
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
            .frame(width: 29, height: 29)
            .background(farbe, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Coverbild von Discogs mit Platzhalter.
struct Coverbild: View {
    var adresse: String
    var name = ""
    var rundung: CGFloat = 8

    var body: some View {
        Rectangle()
            .fill(Color.gray.opacity(0.22))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                #if SWIFTBROWSER
                Vorfuehrcover(name: name)
                #else
                Netzbild(adresse: adresse)
                #endif
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: rundung, style: .continuous))
            .accessibilityLabel(name.isEmpty ? "Cover" : "Cover von \(name)")
    }
}

/// Geldbetrag zum Eintippen, z. B. "12,50".
struct Geldfeld: View {
    var titel: String
    @Binding var wert: Double?
    @State private var text = ""
    @FocusState private var aktiv: Bool

    var body: some View {
        HStack {
            Text(titel).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 4)
            TextField("0,00", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused($aktiv)
                .frame(maxWidth: 90)
            Text("€").foregroundStyle(.secondary)
        }
        .onAppear { text = Geld.eingabe(wert) }
        .onChange(of: text) { _, neu in if aktiv { wert = Geld.lesen(neu) } }
        .onChange(of: aktiv) { _, an in if !an { text = Geld.eingabe(wert) } }
        .onChange(of: wert) { _, neu in if !aktiv { text = Geld.eingabe(neu) } }
    }
}

struct Zustandswahl: View {
    var titel: String
    @Binding var zustand: Zustand

    var body: some View {
        Picker(titel, selection: $zustand) {
            ForEach(Zustand.allCases) { z in
                Text("\(z.kuerzel) · \(z.deutsch)").tag(z)
            }
        }
    }
}

struct TastaturFertig: ViewModifier {
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") {
                    #if !SWIFTBROWSER
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    #endif
                }
            }
        }
    }
}

#if !SWIFTBROWSER
/// Hält fertig entpackte Cover im Arbeitsspeicher. Apples AsyncImage lädt beim Scrollen jedes Mal neu.
@MainActor
enum Coverspeicher {
    private static let bilder: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 250; return c }()

    static func sofort(_ adresse: String) -> UIImage? { bilder.object(forKey: adresse as NSString) }

    static func laden(_ adresse: String) async -> UIImage? {
        if let da = sofort(adresse) { return da }
        guard let url = URL(string: adresse), !adresse.isEmpty else { return nil }
        // Cover ändern sich nicht, deshalb zuerst die Kopie auf dem iPhone nehmen.
        let anfrage = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
        guard let (daten, _) = try? await URLSession.shared.data(for: anfrage),
              let bild = await UIImage(data: daten)?.byPreparingForDisplay() else { return nil }
        bilder.setObject(bild, forKey: adresse as NSString)
        return bild
    }
}

private struct Netzbild: View {
    var adresse: String
    @State private var bild: UIImage?

    var body: some View {
        Group {
            if let b = bild ?? Coverspeicher.sofort(adresse) {
                Image(uiImage: b).resizable().scaledToFill()
            } else {
                Image(systemName: "opticaldisc").font(.title2).foregroundStyle(.secondary)
            }
        }
        .task(id: adresse) {
            bild = Coverspeicher.sofort(adresse)
            if bild == nil { bild = await Coverspeicher.laden(adresse) }
        }
    }
}
#endif
