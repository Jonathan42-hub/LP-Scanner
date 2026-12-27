#if !SWIFTBROWSER
import AVFoundation
import Combine
import CoreImage
import UIKit
import Vision

/// Holt Bilder von der Rückkamera und lässt Apples Texterkennung direkt auf dem iPhone darüberlaufen.
/// Es verlässt dabei kein Bild das Gerät.
final class Kamera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Zustand { case aus, laeuft, verboten, fehlt }

    @Published private(set) var zustand: Zustand = .aus
    @Published private(set) var lampeAn = false

    /// Die Fotoscanner-Kamera muss diese hier zuerst abschalten, zwei zugleich erlaubt iOS nicht.
    private(set) static weak var laufende: Kamera?
    private var spaeterAus: DispatchWorkItem?

    let sitzung = AVCaptureSession()
    /// Wird auf dem Hauptthread aufgerufen.
    var beiFund: ((Bildfund) -> Void)?

    private let ausgang = AVCaptureVideoDataOutput()
    private let sitzungsReihe = DispatchQueue(label: "lp.kamera.sitzung")
    private let bildReihe = DispatchQueue(label: "lp.kamera.bilder", qos: .userInitiated)
    private let kontext = CIContext(options: [.cacheIntermediates: false])
    private var eingerichtet = false
    private var geraet: AVCaptureDevice?

    // Nur auf `bildReihe` benutzen.
    private var letzteAuswertung = 0.0
    private var letzterText = 0.0
    /// Wiederverwendet, damit Vision nicht für jedes Bild neu anfangen muss.
    private let rechtecke: VNDetectRectanglesRequest = {
        let r = VNDetectRectanglesRequest()
        r.minimumAspectRatio = 0.75
        r.maximumAspectRatio = 1.0
        r.minimumSize = 0.18
        r.maximumObservations = 12
        r.quadratureTolerance = 25
        r.minimumConfidence = 0.6
        return r
    }()
    private let codes: VNDetectBarcodesRequest = {
        let c = VNDetectBarcodesRequest()
        c.symbologies = [.ean13, .ean8, .upce]
        return c
    }()
    private let texte: VNRecognizeTextRequest = {
        let t = VNRecognizeTextRequest()
        t.recognitionLevel = .accurate
        t.usesLanguageCorrection = false
        t.recognitionLanguages = ["en-US", "de-DE"]
        t.minimumTextHeight = 0.012
        return t
    }()

    // Über `sperre` geschützt.
    private let sperre = NSLock()
    private var letzterPuffer: CVPixelBuffer?
    private var _textbereich: CGRect?
    private var _pause = false

    /// Ausschnitt mit offenen Covern (0…1, Ursprung oben links). `nil`: Text ist gerade nicht dringend.
    var textbereich: CGRect? {
        get { sperre.lock(); defer { sperre.unlock() }; return _textbereich }
        set { sperre.lock(); _textbereich = newValue; sperre.unlock() }
    }

    /// Wird das iPhone heiß, arbeitet die App langsamer, bevor iOS sie ausbremst.
    private var bremse: Double {
        switch ProcessInfo.processInfo.thermalState {
        case .serious: return 2
        case .critical: return 4
        default: return 1
        }
    }

    private var pause: Bool {
        get { sperre.lock(); defer { sperre.unlock() }; return _pause }
        set { sperre.lock(); _pause = newValue; sperre.unlock() }
    }

    /// Für kurze Blicke auf eine Platte: Es wird nichts mehr ausgewertet, aber die Kamera bleibt noch
    /// acht Sekunden an. So ist das Livebild beim Zurückkommen sofort da.
    func pausieren() {
        pause = true
        spaeterAus?.cancel()
        let aus = DispatchWorkItem { [weak self] in self?.stoppen() }
        spaeterAus = aus
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: aus)
    }

    func starten() {
        spaeterAus?.cancel()
        pause = false
        Kamera.laufende = self
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: los()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] erlaubt in
                if erlaubt { self?.los() } else { self?.melde(.verboten) }
            }
        default: melde(.verboten)
        }
    }

    func stoppen() {
        spaeterAus?.cancel()
        pause = true
        sitzungsReihe.async { [self] in
            if sitzung.isRunning { sitzung.stopRunning() }
            sperre.lock(); letzterPuffer = nil; sperre.unlock()
            melde(.aus)
        }
        DispatchQueue.main.async { self.lampeAn = false }
    }

    private func melde(_ neu: Zustand) {
        DispatchQueue.main.async { self.zustand = neu }
    }

    private func los() {
        sitzungsReihe.async { [self] in
            if !eingerichtet { eingerichtet = einrichten() }
            guard eingerichtet else { melde(.fehlt); return }
            if !sitzung.isRunning { sitzung.startRunning() }
            melde(.laeuft)
        }
    }

    private func einrichten() -> Bool {
        guard let kamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let eingang = try? AVCaptureDeviceInput(device: kamera) else { return false }
        geraet = kamera
        sitzung.beginConfiguration()
        defer { sitzung.commitConfiguration() }
        sitzung.sessionPreset = .hd1920x1080
        guard sitzung.canAddInput(eingang), sitzung.canAddOutput(ausgang) else { return false }
        sitzung.addInput(eingang)
        sitzung.addOutput(ausgang)
        ausgang.alwaysDiscardsLateVideoFrames = true
        ausgang.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        ausgang.setSampleBufferDelegate(self, queue: bildReihe)
        // Bilder kommen dadurch schon hochkant an.
        if let verbindung = ausgang.connection(with: .video), verbindung.isVideoRotationAngleSupported(90) {
            verbindung.videoRotationAngle = 90
        }
        if (try? kamera.lockForConfiguration()) != nil {
            if kamera.isFocusModeSupported(.continuousAutoFocus) { kamera.focusMode = .continuousAutoFocus }
            kamera.unlockForConfiguration()
        }
        return true
    }

    func lampeUmschalten() {
        guard let geraet, geraet.hasTorch, (try? geraet.lockForConfiguration()) != nil else { return }
        geraet.torchMode = lampeAn ? .off : .on
        geraet.unlockForConfiguration()
        lampeAn.toggle()
    }

    // MARK: Auswertung

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if pause { return }
        let jetzt = CACurrentMediaTime(), bremse = self.bremse
        // Rechtecke und Barcodes sind schnell gefunden, deshalb laufen sie rund 15-mal pro Sekunde mit.
        guard jetzt - letzteAuswertung >= 0.06 * bremse, let puffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Text zu lesen dauert am längsten. Ist nichts offen, genügt zweimal pro Sekunde ein Blick aufs ganze Bild.
        let offen = textbereich
        let liestText = jetzt - letzterText >= (offen == nil ? 0.5 : 0.12) * bremse
        let ausschnitt = offen ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        if liestText { texte.regionOfInterest = Self.drehen(ausschnitt) }

        do {
            let anfragen: [VNRequest] = liestText ? [rechtecke, codes, texte] : [rechtecke, codes]
            try VNImageRequestHandler(cvPixelBuffer: puffer, orientation: .up, options: [:]).perform(anfragen)
        } catch {
            letzteAuswertung = CACurrentMediaTime()
            return
        }

        var gelesen: [GelesenerText] = []
        if liestText {
            letzterText = CACurrentMediaTime()
            sperre.lock(); letzterPuffer = puffer; sperre.unlock()
            // Vision gibt die Rahmen im Verhältnis zum Ausschnitt an.
            gelesen = (texte.results ?? []).compactMap { b in
                guard let k = b.topCandidates(1).first, k.confidence >= 0.3 else { return nil }
                return GelesenerText(text: k.string, rahmen: Verfolger.ausAusschnitt(Self.drehen(b.boundingBox), ausschnitt),
                                     sicher: k.confidence >= 0.9)
            }
        }

        let fund = Bildfund(
            cover: (rechtecke.results ?? []).map { Self.drehen($0.boundingBox) },
            texte: gelesen,
            codes: (codes.results ?? []).compactMap { b in
                b.payloadStringValue.map { GelesenerCode(wert: $0, rahmen: Self.drehen(b.boundingBox)) }
            },
            seitenverhaeltnis: Double(CVPixelBufferGetWidth(puffer)) / Double(CVPixelBufferGetHeight(puffer)))
        letzteAuswertung = CACurrentMediaTime()
        DispatchQueue.main.async { [weak self] in self?.beiFund?(fund) }
    }

    /// Vision zählt von unten links, die Oberfläche von oben links.
    private static func drehen(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
    }

    /// Merkt sich ein Cover aus dem letzten Kamerabild. Ausgeschnitten wird erst,
    /// wenn der Bildvergleich es wirklich braucht, und dann nicht auf dem Hauptthread.
    func ausschnitt(_ r: CGRect) -> (() -> CGImage?)? {
        sperre.lock(); let puffer = letzterPuffer; sperre.unlock()
        guard let puffer else { return nil }
        let kontext = self.kontext
        return {
            let bild = CIImage(cvPixelBuffer: puffer)
            let b = bild.extent.width, h = bild.extent.height
            let feld = CGRect(x: r.minX * b, y: (1 - r.maxY) * h, width: r.width * b, height: r.height * h)
                .integral.intersection(bild.extent)
            guard !feld.isNull, feld.width > 40, feld.height > 40 else { return nil }
            return kontext.createCGImage(bild, from: feld)
        }
    }
}

/// Vergleicht das Kamerabild mit den Coverbildern von Discogs.
/// Apple berechnet dafür auf dem Gerät einen "Fingerabdruck" je Bild.
enum Bildvergleich {
    static func abstaende(_ kamerabild: CGImage, _ kandidaten: [Pressung]) async -> [Int: Double] {
        guard let vorlage = abdruck(kamerabild) else { return [:] }
        return await withTaskGroup(of: (Int, Double)?.self) { gruppe in
            for p in kandidaten {
                guard let url = URL(string: p.bildKlein), !p.bildKlein.isEmpty else { continue }
                gruppe.addTask {
                    guard let (daten, _) = try? await URLSession.shared.data(from: url),
                          let bild = UIImage(data: daten)?.cgImage, let anderer = abdruck(bild) else { return nil }
                    var abstand: Float = 0
                    guard (try? vorlage.computeDistance(&abstand, to: anderer)) != nil else { return nil }
                    return (p.id, Double(abstand))
                }
            }
            var ergebnis: [Int: Double] = [:]
            for await paar in gruppe { if let paar { ergebnis[paar.0] = paar.1 } }
            return ergebnis
        }
    }

    private static func abdruck(_ bild: CGImage) -> VNFeaturePrintObservation? {
        let anfrage = VNGenerateImageFeaturePrintRequest()
        try? VNImageRequestHandler(cgImage: bild, options: [:]).perform([anfrage])
        return anfrage.results?.first
    }
}
#endif
