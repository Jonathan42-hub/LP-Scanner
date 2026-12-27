#if !SWIFTBROWSER
import AVFoundation
import SwiftUI
import UIKit

/// Zeigt das Livebild der Kamera in SwiftUI an.
struct Kamerabild: UIViewRepresentable {
    let sitzung: AVCaptureSession

    final class Flaeche: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var vorschau: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Flaeche {
        let flaeche = Flaeche()
        flaeche.backgroundColor = .black
        flaeche.vorschau.session = sitzung
        flaeche.vorschau.videoGravity = .resizeAspectFill
        return flaeche
    }

    func updateUIView(_ uiView: Flaeche, context: Context) {}
}
#endif
