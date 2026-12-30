import AVFoundation
import UIKit
import SwiftUI
import Combine

class CameraManager: NSObject, ObservableObject {
    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private let frameQueue = DispatchQueue(label: "camera.frame.queue")
    private let ciContext = CIContext()
    private var device: AVCaptureDevice?
    private var isConfigured = false
    private var authRequested = false
    private var lastPublish: CFTimeInterval = 0

    @Published var latestFrame: CGImage?
    @Published var isRunning = false
    @Published var minZoom: CGFloat = 1
    @Published var maxZoom: CGFloat = 5
    @Published var statusMessage: String?

    // Current zoom and an approximate 35mm-equivalent focal length for the stamp.
    var currentZoomFactor: CGFloat {
        device?.videoZoomFactor ?? 1
    }

    var focalLengthMM: Double {
        guard let d = device else { return 26 }
        let fov = Double(d.activeFormat.videoFieldOfView)
        let base = fov > 0 ? 18.0 / tan(fov * .pi / 360.0) : 26.0
        return base * Double(d.videoZoomFactor)
    }

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sessionRuntimeError(_:)),
            name: .AVCaptureSessionRuntimeError,
            object: session
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sessionInterruptionEnded(_:)),
            name: .AVCaptureSessionInterruptionEnded,
            object: session
        )
    }

    @objc private func appWillEnterForeground() {
        if AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            start()
        }
    }

    @objc private func sessionRuntimeError(_ note: Notification) {
        start()
    }

    @objc private func sessionInterruptionEnded(_ note: Notification) {
        start()
    }

    private func setStatus(_ message: String?) {
        DispatchQueue.main.async { self.statusMessage = message }
    }

    // Must be called on sessionQueue.
    private func configureIfNeeded() {
        guard !isConfigured else { return }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }

        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }

        // The wide-angle camera is the most reliable on all iPhones.
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInWideAngleCamera,
            .builtInDualWideCamera,
            .builtInTripleCamera
        ]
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
            setStatus("Camera is not available on this device.")
            return
        }
        self.device = device
        session.addInput(input)

        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: frameQueue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            setStatus("Camera is not available on this device.")
            return
        }
        session.addOutput(output)
        // Rotate the frames to portrait so the captured photo and the AI image are upright.
        if let connection = output.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
        }
        session.commitConfiguration()
        isConfigured = true

        let minZ = CGFloat(device.minAvailableVideoZoomFactor)
        let maxZ = min(8, CGFloat(device.maxAvailableVideoZoomFactor))
        DispatchQueue.main.async {
            self.minZoom = minZ
            self.maxZoom = maxZ
            self.statusMessage = nil
        }
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            sessionQueue.async { [weak self] in
                guard let self = self else { return }
                self.configureIfNeeded()
                guard self.isConfigured else { return }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
                let running = self.session.isRunning
                DispatchQueue.main.async {
                    self.isRunning = running
                    self.statusMessage = running ? nil : "Camera could not start. Try again."
                }
            }
        case .notDetermined:
            if authRequested { return }
            authRequested = true
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.authRequested = false
                    if granted {
                        self.start()
                    } else {
                        self.statusMessage = "Camera access is off. Turn it on in Settings."
                    }
                }
            }
        default:
            setStatus("Camera access is off. Turn it on in Settings.")
        }
    }

    func stop() {
        setTorch(false)
        sessionQueue.async { [weak self] in
            guard let self = self, self.session.isRunning else { return }
            self.session.stopRunning()
            DispatchQueue.main.async { self.isRunning = false }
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

    func rampZoom(_ factor: CGFloat, duration: Double = 0.8) {
        guard let device = device else { return }
        let clamped = max(min(factor, device.maxAvailableVideoZoomFactor), device.minAvailableVideoZoomFactor)
        if (try? device.lockForConfiguration()) != nil {
            let delta = abs(clamped - device.videoZoomFactor)
            let rate = max(Float(delta) / Float(max(duration, 0.1)), 1.0)
            let capped = min(rate, Float(device.maxAvailableVideoZoomFactor))
            device.ramp(toVideoZoomFactor: clamped, withRate: capped)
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
        let now = CACurrentMediaTime()
        guard now - lastPublish >= 0.1 else { return }
        lastPublish = now
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.latestFrame = cgImage
        }
    }
}
