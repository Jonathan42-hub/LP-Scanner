import SwiftUI

struct ScannerAnsicht: View {
    var aktiv: Bool
    var zuEinstellungen: () -> Void

    @EnvironmentObject private var zugang: Zugang
    @EnvironmentObject private var sammlung: Sammlung
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var oeffne
    @AppStorage("gelbAb") private var gelbAb = Preisgrenzen.gelbStandard
    @AppStorage("wertvollAb") private var rotAb = Preisgrenzen.rotStandard
    @AppStorage("violettAb") private var violettAb = Preisgrenzen.violettStandard
    @StateObject private var modell = ScannerModell()
    #if !SWIFTBROWSER
    @StateObject private var kamera = Kamera()
    #endif
    @State private var gewaehlt: Fundstueck?
    @State private var sucheOffen = false
    @State private var farbenOffen = false

    private var kameraSollLaufen: Bool { aktiv && phase == .active && gewaehlt == nil && !sucheOffen && !farbenOffen }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            livebild
            Markenebene(marken: modell.marken, grenzen: grenzen, angetippt: angetippt)
            VStack(spacing: 10) {
                kopfzeile
                Spacer()
                meldung
                ablage
            }
            .padding(.bottom, 8)
        }
        .environment(\.colorScheme, .dark)
        .onAppear { verbinden(); kameraAnpassen() }
        .onChange(of: zugang.token) { _, _ in verbinden() }
        .onChange(of: sammlung.stand) { _, _ in modell.setzeEigene(sammlung.platten.map(\.pressung)) }
        #if !SWIFTBROWSER
        .sensoryFeedback(.success, trigger: modell.neueFunde) { alt, neu in neu > alt }
        #endif
        .onChange(of: kameraSollLaufen) { _, _ in kameraAnpassen() }
        .sheet(item: $gewaehlt) { fund in
            PlatteAnsicht(treffer: fund.treffer, falschErkannt: { modell.verwerfen(fund.treffer.pressung) })
        }
        .sheet(isPresented: $sucheOffen) { SucheAnsicht() }
        .sheet(isPresented: $farbenOffen) {
            NavigationStack {
                PreisfarbenAnsicht()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { farbenOffen = false } } }
            }
        }
    }

    // MARK: Kamera

    @ViewBuilder private var livebild: some View {
        #if SWIFTBROWSER
        Vorfuehrkamera(modell: modell)
        #else
        Kamerabild(sitzung: kamera.sitzung).ignoresSafeArea()
        switch kamera.zustand {
        case .verboten:
            leerstand("Kamera nicht erlaubt", "Erlaube den Zugriff in den iPhone-Einstellungen, dann kann die App Cover erkennen.") {
                if let url = URL(string: UIApplication.openSettingsURLString) { oeffne(url) }
            }
        case .fehlt:
            leerstand("Keine Kamera gefunden", "Du kannst Platten trotzdem über die Suche finden.", knopf: "Suche öffnen") { sucheOffen = true }
        default: EmptyView()
        }
        #endif
    }

    private func leerstand(_ titel: String, _ text: String, knopf: String = "Einstellungen öffnen", aktion: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Text(titel).font(.title3.bold())
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button(knopf, action: aktion).buttonStyle(.borderedProminent)
        }
        .foregroundStyle(.white)
        .padding(32)
    }

    private func verbinden() {
        modell.setzeEigene(sammlung.platten.map(\.pressung))
        modell.verbinde(zugang.datenbank)
        #if !SWIFTBROWSER
        kamera.beiFund = { [weak modell] fund in
            MainActor.assumeIsolated { modell?.empfange(fund) }
        }
        modell.beiTextbereich = { [weak kamera] in kamera?.textbereich = $0 }
        modell.bildvergleich = { [weak kamera] rahmen in
            guard let ausschneiden = kamera?.ausschnitt(rahmen) else { return nil }
            return { kandidaten in
                guard let bild = ausschneiden() else { return [:] }
                return await Bildvergleich.abstaende(bild, kandidaten)
            }
        }
        #endif
    }

    private func kameraAnpassen() {
        #if !SWIFTBROWSER
        if kameraSollLaufen {
            kamera.starten()
        } else if aktiv && phase == .active {
            kamera.pausieren()
        } else {
            kamera.stoppen()
        }
        // Beim Scannen soll sich das iPhone nicht sperren.
        UIApplication.shared.isIdleTimerDisabled = kameraSollLaufen
        #endif
    }

    private var grenzen: Preisgrenzen { Preisgrenzen(gelb: gelbAb, rot: rotAb, violett: violettAb) }

    private func angetippt(_ spur: Spur) {
        switch spur.status {
        case .gefunden(let t): gewaehlt = Fundstueck(id: UUID(), treffer: t)
        case .unbekannt: sucheOffen = true
        default: break
        }
    }

    // MARK: Bedienung

    private var kopfzeile: some View {
        HStack(spacing: 12) {
            #if !SWIFTBROWSER
            rundknopf(kamera.lampeAn ? "flashlight.on.fill" : "flashlight.off.fill", "Licht") { kamera.lampeUmschalten() }
            #else
            rundknopf("flashlight.off.fill", "Licht") {}
            #endif
            Spacer()
            rundknopf("paintpalette", "Preisfarben ändern") { farbenOffen = true }
            rundknopf("magnifyingglass", "Von Hand suchen") { sucheOffen = true }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private func rundknopf(_ symbol: String, _ name: String, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white).frame(width: 48, height: 48)
                .contentShape(Circle())
                .glas(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }

    @ViewBuilder private var meldung: some View {
        if zugang.datenbank == nil {
            VStack(spacing: 10) {
                Text("Für die Preise braucht die App einmalig deinen kostenlosen Discogs-Token.")
                    .font(.subheadline).multilineTextAlignment(.center)
                Button("Token eintragen", action: zuEinstellungen)
                    .buttonStyle(.borderedProminent).grosserKnopf()
            }
            .foregroundStyle(.white).padding(20)
            .glas(RoundedRectangle(cornerRadius: 28, style: .continuous)).padding(.horizontal, 16)
        } else if let hinweis = modell.hinweis {
            Text(hinweis).font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 12).glas(RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 16)
        } else if modell.funde.isEmpty && modell.siehtNichts {
            Text("Halte die Kamera auf ein Cover. Mehrere nebeneinander gehen auch.")
                .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 12).glas(RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 24)
        }
    }

    @ViewBuilder private var ablage: some View {
        if !modell.funde.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(modell.funde.count == 1 ? "1 Platte" : "\(modell.funde.count) Platten").font(.subheadline.bold())
                    let summe = modell.funde.compactMap { $0.treffer.von }.reduce(0, +)
                    if summe > 0 {
                        Text("ab \(Geld.kurz(summe, "EUR"))").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                    }
                    Spacer(minLength: 0)
                    if neue.count > 1 {
                        Button("Alle sichern") {
                            for p in neue { sammlung.sichern(Platte(pressung: p)) }
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    Button("Leeren") { modell.leeren() }.font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white).padding(.horizontal, 18)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(modell.funde) { f in fundkarte(f) }
                    }
                    .padding(.horizontal, 18)
                }
                .frame(height: 132)
            }
            .padding(.vertical, 12)
            .glas(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 10)
        }
    }

    /// Funde, die noch nicht in der Sammlung sind.
    private var neue: [Pressung] { modell.funde.map(\.treffer.pressung).filter { !sammlung.enthaelt($0) } }

    private func fundkarte(_ f: Fundstueck) -> some View {
        Button { gewaehlt = f } label: {
            VStack(alignment: .leading, spacing: 4) {
                Coverbild(adresse: f.treffer.pressung.bildKlein, name: f.treffer.pressung.name)
                    .frame(width: 84, height: 84)
                    .overlay(alignment: .topTrailing) {
                        if sammlung.enthaelt(f.treffer.pressung) {
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white)
                                .frame(width: 20, height: 20).background(Color.green, in: Circle()).padding(4)
                                .accessibilityLabel("In deiner Sammlung")
                        }
                    }
                Text(f.treffer.pressung.titel).font(.caption.weight(.semibold)).lineLimit(1)
                Etikett(text: f.treffer.schild, stufe: grenzen.stufe(f.treffer.von), groesse: 11)
            }
            .foregroundStyle(.white).frame(width: 84)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { sammlung.sichern(Platte(pressung: f.treffer.pressung)) } label: { Label("In die Sammlung", systemImage: "plus") }
            Button(role: .destructive) { modell.verwerfen(f.treffer.pressung) } label: { Label("Falsch erkannt", systemImage: "xmark") }
        }
    }
}

/// Rahmen und Preisschilder über dem Livebild.
private struct Markenebene: View {
    @ObservedObject var marken: Marken
    var grenzen: Preisgrenzen
    var angetippt: (Spur) -> Void

    var body: some View {
        GeometryReader { g in
            ZStack {
                ForEach(marken.spuren) { spur in marke(spur, in: g.size) }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder private func marke(_ spur: Spur, in groesse: CGSize) -> some View {
        let r = Verfolger.aufBildschirm(spur.rahmen, bild: marken.seitenverhaeltnis, flaeche: groesse)
        ZStack {
            rahmen(spur)
                .frame(width: r.width, height: r.height)
            schild(spur)
        }
        .frame(width: r.width, height: r.height)
        .contentShape(Rectangle())
        .onTapGesture { angetippt(spur) }
        .position(x: r.midX, y: r.midY)
        .animation(.linear(duration: 0.18), value: r)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private func rahmen(_ spur: Spur) -> some View {
        switch spur.status {
        case .gefunden(let t):
            let stufe = grenzen.stufe(t.von)
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(stufe.rahmen, lineWidth: stufe.auffaellig ? 4 : 2.5)
        default:
            if !spur.istMitte {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.45), lineWidth: 1.5)
            }
        }
    }

    @ViewBuilder private func schild(_ spur: Spur) -> some View {
        switch spur.status {
        case .gefunden(let t):
            let stufe = grenzen.stufe(t.von)
            VStack(spacing: 6) {
                Etikett(text: t.schild, stufe: stufe, groesse: stufe.auffaellig ? 21 : 17)
                Text(t.pressung.name)
                    .font(.caption.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(6)
        case .sucht:
            ProgressView().tint(.white).padding(10).background(.black.opacity(0.6), in: Circle())
        case .unbekannt:
            Text("Nicht erkannt. Zeig den Barcode oder tippe hier.")
                .font(.caption.weight(.semibold)).multilineTextAlignment(.center).foregroundStyle(.white)
                .padding(8).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                .padding(6)
        default: EmptyView()
        }
    }
}
