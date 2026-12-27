#if !SWIFTBROWSER
import SwiftUI
import UIKit

/// Live-Scanner für Verkaufsfotos. Löst von selbst aus, wenn das Cover ruhig liegt.
struct FotoscannerAnsicht: View {
    var schon: [Aufnahmeart]
    var beiFoto: (UIImage, Aufnahmeart) -> Void

    @Environment(\.dismiss) private var schliessen
    @StateObject private var kamera = Scankamera()
    @State private var art = Aufnahmeart.vorderseite
    @State private var letztes: UIImage?
    @State private var anzahl = 0
    @State private var blitz = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Button("Fertig") { schliessen() }.font(.body.weight(.semibold))
                    Spacer()
                    if art.hatEcken {
                        Button { kamera.automatisch.toggle() } label: {
                            Label(kamera.automatisch ? "Automatisch" : "Von Hand", systemImage: kamera.automatisch ? "a.circle.fill" : "hand.tap")
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
                .padding(.horizontal, 20)
                sucher
                Text(kamera.fehler ?? art.hinweis).font(.subheadline).multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 24).frame(minHeight: 40)
                Picker("Motiv", selection: $art) {
                    ForEach(Aufnahmeart.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented).padding(.horizontal, 20)
                ausloeser
            }
            .padding(.vertical, 12)
            .foregroundStyle(.white)
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.impact, trigger: anzahl)
        .onAppear {
            art = Aufnahmeart.vorschlag(nach: schon)
            kamera.suchtEcken = art.hatEcken
            kamera.beiFoto = { bild in aufgenommen(bild) }
            kamera.starten()
        }
        .onDisappear { kamera.stoppen() }
        .onChange(of: art) { _, neu in kamera.suchtEcken = neu.hatEcken }
    }

    private var sucher: some View {
        Kamerabild(sitzung: kamera.sitzung)
            .overlay {
                GeometryReader { g in
                    if let e = kamera.ecken {
                        let r = CGRect(origin: .zero, size: g.size)
                        umriss(e, in: r).fill(Color.yellow.opacity(0.10 + 0.25 * kamera.fortschritt))
                        umriss(e, in: r).stroke(Color.yellow, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                    }
                }
            }
            .overlay { Color.white.opacity(blitz ? 0.8 : 0) }
            // Fotos der iPhone-Kamera sind 3:4. So stimmen Bild und Rahmen genau überein.
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 12)
    }

    private var ausloeser: some View {
        ZStack {
            Button { kamera.ausloesen() } label: {
                ZStack {
                    Circle().stroke(.white.opacity(0.35), lineWidth: 5)
                    Circle().trim(from: 0, to: kamera.fortschritt).stroke(Color.yellow, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Circle().fill(.white).padding(8)
                }
                .frame(width: 76, height: 76)
            }
            .buttonStyle(.plain).disabled(!kamera.bereit).accessibilityLabel("Foto aufnehmen")
            HStack {
                if let letztes {
                    Image(uiImage: letztes).resizable().scaledToFill().frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text(anzahl == 1 ? "1 Foto" : "\(anzahl) Fotos").font(.subheadline)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
        }
    }

    private func aufgenommen(_ bild: UIImage) {
        beiFoto(bild, art)
        letztes = bild.preparingThumbnail(of: CGSize(width: 156, height: 208))
        anzahl += 1
        withAnimation(.easeOut(duration: 0.08)) { blitz = true }
        withAnimation(.easeIn(duration: 0.25).delay(0.08)) { blitz = false }
        // Wer von vorne nach hinten scannt, muss nichts umstellen.
        art = art.naechste
    }
}
#endif
