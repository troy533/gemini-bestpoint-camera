import SwiftUI
import AVFoundation

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        context.coordinator.preview = preview
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.preview?.frame = uiView.bounds
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    class Coordinator { var preview: AVCaptureVideoPreviewLayer? }
}
