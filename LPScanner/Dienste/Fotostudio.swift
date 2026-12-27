import UIKit
#if !SWIFTBROWSER
import CoreImage
import Photos
import Vision
#endif

/// Macht aus einem Handyfoto ein Verkaufsfoto. Alles läuft auf dem iPhone.
/// Das Cover selbst wird nur geradegezogen, nie retuschiert.
enum Fotostudio {
    private static func zeichnen(_ groesse: CGSize, deckend: Bool = true, _ inhalt: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = deckend
        return UIGraphicsImageRenderer(size: groesse, format: format).image { inhalt($0.cgContext) }
    }

    /// Dreht das Foto richtig herum und verkleinert es auf ein vernünftiges Maß.
    static func aufrecht(_ bild: UIImage, max grenze: CGFloat = 2600) -> UIImage {
        #if SWIFTBROWSER
        return bild
        #else
        let b = bild.size.width * bild.scale, h = bild.size.height * bild.scale
        guard b > 0, h > 0 else { return bild }
        let f = min(1, grenze / Swift.max(b, h))
        let ziel = CGSize(width: (b * f).rounded(), height: (h * f).rounded())
        return zeichnen(ziel) { _ in bild.draw(in: CGRect(origin: .zero, size: ziel)) }
        #endif
    }

    /// Legt das freigestellte Motiv mit Schatten auf den Hintergrund.
    static func montieren(_ motiv: UIImage, auf hintergrund: Hintergrund, format: Fotoformat, breite: CGFloat, farbquelle: UIImage) -> UIImage {
        if hintergrund == .ohne { return motiv }
        let flaeche = format.groesse(breite: breite)
        let farben = hintergrund == .passend ? verwischt(farbquelle) : nil
        return zeichnen(flaeche) { cg in
            if let farben {
                cg.interpolationQuality = .high
                // Etwas größer zeichnen, damit der Rand nicht ausfranst.
                farben.draw(in: Fotolage.fuellend(farben.size, in: flaeche).insetBy(dx: -flaeche.width * 0.12, dy: -flaeche.height * 0.12))
                cg.setFillColor(UIColor(white: 0, alpha: 0.22).cgColor)
                cg.fill(CGRect(origin: .zero, size: flaeche))
            } else if let name = hintergrund.datei, let textur = UIImage(named: name) {
                textur.draw(in: Fotolage.fuellend(textur.size, in: flaeche))
            } else {
                cg.setFillColor(UIColor.white.cgColor)
                cg.fill(CGRect(origin: .zero, size: flaeche))
            }
            let platz = Fotolage.mittig(motiv.size, in: flaeche)
            // Zwei Schatten: ein weicher vom Raumlicht und ein enger dort, wo das Cover aufliegt.
            for (tiefe, weich, dunkel) in [(0.018, 0.05, 0.38), (0.003, 0.008, 0.45)] as [(CGFloat, CGFloat, CGFloat)] {
                mitSchatten(cg, platz, versatz: CGSize(width: breite * tiefe * 0.35, height: breite * tiefe), weich: breite * weich, dunkel: dunkel) {
                    motiv.draw(in: platz)
                }
            }
        }
    }

    private static func mitSchatten(_ cg: CGContext, _ platz: CGRect, versatz: CGSize, weich: CGFloat, dunkel: CGFloat, _ inhalt: () -> Void) {
        #if SWIFTBROWSER
        // Die Browser-Vorschau kennt keine weichen Schatten, deshalb gestapelte Flächen.
        let stufen = 14
        cg.setFillColor(UIColor(white: 0, alpha: dunkel / CGFloat(stufen)).cgColor)
        for i in 0..<stufen {
            let d = weich * (CGFloat(i) / CGFloat(stufen) - 0.5)
            cg.fill(platz.offsetBy(dx: versatz.width, dy: versatz.height).insetBy(dx: -d, dy: -d))
        }
        inhalt()
        #else
        cg.saveGState()
        cg.setShadow(offset: versatz, blur: weich, color: UIColor(white: 0, alpha: dunkel).cgColor)
        inhalt()
        cg.restoreGState()
        #endif
    }

    /// Winzig verkleinert und groß gezogen ergibt einen weichen Verlauf in den Farben des Covers.
    private static func verwischt(_ bild: UIImage) -> UIImage {
        let klein = CGSize(width: 9, height: 9)
        return zeichnen(klein) { _ in bild.draw(in: CGRect(origin: .zero, size: klein)) }
    }

    #if SWIFTBROWSER
    static func ecken(in bild: UIImage) -> Ecken? { nil }
    static func motiv(in bild: UIImage) -> UIImage? { UIImage(named: "vf_platte") }
    /// Die Browser-Vorschau kann nicht entzerren und zeigt fertige Beispiele.
    static func entzerren(_ bild: UIImage, _ ecken: Ecken) -> UIImage {
        UIImage(named: ecken.obenLinks.x > 0.15 ? "vf_cut_vorne" : "vf_cut_hinten") ?? bild
    }
    static func sichern(_ bilder: [UIImage]) async throws {}
    #else
    private static let kontext = CIContext()

    /// Sucht das Cover im fertigen Foto.
    static func ecken(in bild: UIImage) -> Ecken? {
        guard let cg = bild.cgImage else { return nil }
        let rechtecke = VNDetectRectanglesRequest()
        rechtecke.minimumAspectRatio = 0.6
        rechtecke.maximumAspectRatio = 1.0
        rechtecke.minimumSize = 0.25
        rechtecke.maximumObservations = 8
        rechtecke.quadratureTolerance = 30
        rechtecke.minimumConfidence = 0.5
        let dokument = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([rechtecke, dokument])
        let gefunden = (rechtecke.results ?? []).map(Ecken.init(vision:)).filter(\.gueltig)
        // Das größte Rechteck ist die Hülle, kleinere sind meist Teile des Covermotivs.
        if let groesstes = gefunden.max(by: { $0.flaeche < $1.flaeche }) { return groesstes }
        return (dokument.results ?? []).map(Ecken.init(vision:)).first(where: \.gueltig)
    }

    /// Zieht ein schräg fotografiertes Cover gerade.
    static func entzerren(_ bild: UIImage, _ ecken: Ecken) -> UIImage {
        guard let cg = bild.cgImage, ecken.gueltig else { return bild }
        let b = CGFloat(cg.width), h = CGFloat(cg.height)
        // Core Image zählt von unten.
        func punkt(_ p: CGPoint) -> CIVector { CIVector(x: p.x * b, y: (1 - p.y) * h) }
        let gerade = CIImage(cgImage: cg).applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": punkt(ecken.obenLinks), "inputTopRight": punkt(ecken.obenRechts),
            "inputBottomRight": punkt(ecken.untenRechts), "inputBottomLeft": punkt(ecken.untenLinks),
        ])
        guard let fertig = kontext.createCGImage(gerade, from: gerade.extent) else { return bild }
        let ziel = ecken.zielgroesse(bild: CGSize(width: b, height: h))
        return zeichnen(ziel) { $0.interpolationQuality = .high; UIImage(cgImage: fertig).draw(in: CGRect(origin: .zero, size: ziel)) }
    }

    /// Stellt die Platte frei, genau wie das lange Drücken auf ein Motiv in der Fotos-App.
    static func motiv(in bild: UIImage) -> UIImage? {
        guard let cg = bild.cgImage else { return nil }
        let anfrage = VNGenerateForegroundInstanceMaskRequest()
        let arbeit = VNImageRequestHandler(cgImage: cg, options: [:])
        guard (try? arbeit.perform([anfrage])) != nil, let maske = anfrage.results?.first, !maske.allInstances.isEmpty,
              let puffer = try? maske.generateMaskedImage(ofInstances: maske.allInstances, from: arbeit, croppedToInstancesExtent: true)
        else { return nil }
        let ci = CIImage(cvPixelBuffer: puffer)
        return kontext.createCGImage(ci, from: ci.extent).map { UIImage(cgImage: $0) }
    }

    struct NichtGesichert: LocalizedError {
        var errorDescription: String? { "Die Fotos ließen sich nicht sichern. Erlaube den Zugriff auf Fotos in den iPhone-Einstellungen." }
    }

    /// Legt die fertigen Fotos in der Mediathek ab, in der richtigen Reihenfolge.
    static func sichern(_ bilder: [UIImage]) async throws {
        let daten = bilder.compactMap { $0.jpegData(compressionQuality: 0.92) }
        guard daten.count == bilder.count else { throw NichtGesichert() }
        // Ausdrücklich nur zum Hinzufügen fragen. Lesen darf und muss die App deine Mediathek nicht.
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { throw NichtGesichert() }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for d in daten { PHAssetCreationRequest.forAsset().addResource(with: .photo, data: d, options: nil) }
            }
        } catch { throw NichtGesichert() }
    }
    #endif
}

#if !SWIFTBROWSER
extension Ecken {
    /// Vision zählt von unten links, die App von oben links.
    init(vision r: VNRectangleObservation) {
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x, y: 1 - q.y) }
        self.init(obenLinks: p(r.topLeft), obenRechts: p(r.topRight), untenRechts: p(r.bottomRight), untenLinks: p(r.bottomLeft))
    }
}
#endif
