#if !SWIFTBROWSER
import AVFoundation
import Combine
import UIKit
import Vision

/// Kamera für Verkaufsfotos: zeigt live die Kanten des Covers und macht Fotos in voller Qualität.
final class Scankamera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    // Nur auf dem Hauptthread ändern.
    @Published private(set) var ecken: Ecken?
    @Published private(set) var fortschritt = 0.0
    @Published private(set) var bereit = false
    @Published private(set) var fehler: String?
    @Published var automatisch = true
    var suchtEcken = true
    /// Wird auf dem Hauptthread aufgerufen.
    var beiFoto: ((UIImage) -> Void)?
    private var waechter = Ruhewaechter()
    private var nimmtAuf = false

    let sitzung = AVCaptureSession()
    private let fotos = AVCapturePhotoOutput()
    private let video = AVCaptureVideoDataOutput()
    private let sitzungsReihe = DispatchQueue(label: "lp.scan.sitzung")
    private let bildReihe = DispatchQueue(label: "lp.scan.bilder", qos: .userInitiated)
    private var eingerichtet = false
    private var letztesBild = 0.0
    private let rechtecke: VNDetectRectanglesRequest = {
        let r = VNDetectRectanglesRequest()
        r.minimumAspectRatio = 0.6
        r.maximumAspectRatio = 1.0
        r.minimumSize = 0.3
        r.maximumObservations = 5
        r.quadratureTolerance = 30
        r.minimumConfidence = 0.6
        return r
    }()

    func starten() {
        Kamera.laufende?.stoppen()
        AVCaptureDevice.requestAccess(for: .video) { [weak self] erlaubt in
            guard let self else { return }
            guard erlaubt else { self.melde("Erlaube den Kamerazugriff in den iPhone-Einstellungen."); return }
            self.sitzungsReihe.async {
                if !self.eingerichtet { self.eingerichtet = self.einrichten() }
                guard self.eingerichtet else { self.melde("Die Kamera ist nicht verfügbar."); return }
                if !self.sitzung.isRunning { self.sitzung.startRunning() }
                DispatchQueue.main.async { self.bereit = true }
            }
        }
    }

    func stoppen() {
        bereit = false
        sitzungsReihe.async { if self.sitzung.isRunning { self.sitzung.stopRunning() } }
    }

    private func melde(_ text: String) { DispatchQueue.main.async { self.fehler = text } }

    private func einrichten() -> Bool {
        guard let kamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let eingang = try? AVCaptureDeviceInput(device: kamera) else { return false }
        sitzung.beginConfiguration()
        defer { sitzung.commitConfiguration() }
        sitzung.sessionPreset = .photo
        guard sitzung.canAddInput(eingang), sitzung.canAddOutput(fotos), sitzung.canAddOutput(video) else { return false }
        sitzung.addInput(eingang)
        sitzung.addOutput(fotos)
        sitzung.addOutput(video)
        video.alwaysDiscardsLateVideoFrames = true
        video.setSampleBufferDelegate(self, queue: bildReihe)
        for ausgang in [fotos, video] as [AVCaptureOutput] {
            if let v = ausgang.connection(with: .video), v.isVideoRotationAngleSupported(90) { v.videoRotationAngle = 90 }
        }
        return true
    }

    func ausloesen() {
        guard bereit, !nimmtAuf else { return }
        nimmtAuf = true
        waechter.ausgeloest()
        fortschritt = 0
        sitzungsReihe.async { self.fotos.capturePhoto(with: AVCapturePhotoSettings(), delegate: self) }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        let bild = photo.fileDataRepresentation().flatMap { UIImage(data: $0) }
        DispatchQueue.main.async {
            self.nimmtAuf = false
            if let bild { self.fehler = nil; self.beiFoto?(bild) } else { self.fehler = "Das Foto hat nicht geklappt. Versuche es noch einmal." }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let jetzt = CACurrentMediaTime()
        guard jetzt - letztesBild >= 0.1, let puffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        letztesBild = jetzt
        try? VNImageRequestHandler(cvPixelBuffer: puffer, orientation: .up, options: [:]).perform([rechtecke])
        let fund = (rechtecke.results ?? []).map(Ecken.init(vision:)).filter(\.gueltig).max { $0.flaeche < $1.flaeche }
        DispatchQueue.main.async { self.zeige(fund, jetzt) }
    }

    private func zeige(_ fund: Ecken?, _ jetzt: TimeInterval) {
        guard suchtEcken else { ecken = nil; fortschritt = 0; return }
        ecken = fund
        guard automatisch, bereit, !nimmtAuf else { fortschritt = 0; return }
        fortschritt = waechter.pruefe(fund, jetzt: jetzt)
        if fortschritt >= 1 { ausloesen() }
    }
}
#endif
