import AVFoundation
import UIKit
import SwiftUI
import Combine

class CameraManager: NSObject, ObservableObject {
    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "camera.queue")
    private let ciContext = CIContext()
    private var device: AVCaptureDevice?
    @Published var latestFrame: CGImage?
    @Published var isRunning = false
    @Published var minZoom: CGFloat = 1
    @Published var maxZoom: CGFloat = 5

    override init() {
        super.init()
        configure()
    }

    private func configure() {
        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        }
        let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera]
        var chosen: AVCaptureDevice?
        for t in types {
            if let d = AVCaptureDevice.default(t, for: .video, position: .back) {
                chosen = d
                break
            }
        }
        guard let device = chosen,
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }
        self.device = device
        session.addInput(input)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        DispatchQueue.main.async {
            self.minZoom = CGFloat(device.minAvailableVideoZoomFactor)
            self.maxZoom = min(8, CGFloat(device.maxAvailableVideoZoomFactor))
        }
    }

    func start() {
        guard !isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
            DispatchQueue.main.async { self?.isRunning = true }
        }
    }

    func stop() {
        setTorch(false)
        guard isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.stopRunning()
            DispatchQueue.main.async { self?.isRunning = false }
        }
    }

    func setZoom(_ factor: CGFloat) {
        guard let device = device else { return }
        let clamped = max(min(factor, device.maxAvailableVideoZoomFactor), device.minAvailableVideoZoomFactor)
        if (try? device.lockForConfiguration()) != nil {
            device.videoZoomFactor = clamped
            device.unlockForConfiguration()
        }
    }

    func setTorch(_ on: Bool) {
        guard let device = device, device.hasTorch else { return }
        if (try? device.lockForConfiguration()) != nil {
            if on {
                try? device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
        }
    }

    func captureJPEG() -> Data? {
        guard let cg = latestFrame else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: 0.8)
    }
}

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.latestFrame = cgImage
        }
    }
}
