import SwiftUI
import UIKit

enum AspectRatioOption: String, CaseIterable, Identifiable {
    case r4x5 = "4:5"
    case r9x16 = "9:16"
    case r3x4 = "3:4"
    case r1x1 = "1:1"
    case r16x9 = "16:9"
    case r3x2 = "3:2"

    var id: String { rawValue }

    var ratio: CGFloat {
        switch self {
        case .r4x5: return 4.0 / 5.0
        case .r9x16: return 9.0 / 16.0
        case .r3x4: return 3.0 / 4.0
        case .r1x1: return 1.0
        case .r16x9: return 16.0 / 9.0
        case .r3x2: return 3.0 / 2.0
        }
    }
}

struct ContentView: View {
    @StateObject private var camera = CameraManager()

    @State private var apiKey: String = UserDefaults.standard.string(forKey: "geminiApiKey") ?? ""
    @State private var model: String = ContentView.storedModel()

    // The old default model was slow. Move anyone still on it to the fast one.
    private static func storedModel() -> String {
        let saved = UserDefaults.standard.string(forKey: "geminiModel") ?? ""
        if saved.isEmpty || saved == "gemini-3.8-flash" { return GeminiService.defaultModel }
        return saved
    }

    @State private var showGrid = true
    @State private var showHorizon = false
    @State private var torchOn = false
    @State private var zoom: CGFloat = 1.0
    @State private var aspectChoice: AspectRatioOption = .r4x5

    enum ScanPhase: Equatable { case idle, scanning, guiding, framing, ready }
    @State private var phase: ScanPhase = .idle
    @State private var guide: ShotGuide?
    @State private var subjectName = ""
    @State private var moveHint = ""
    @State private var readyHint = ""
    @State private var scanToken = UUID()

    @State private var error: String?
    @State private var showSettings = false
    @State private var editorImage: UIImage?
    @State private var showEditor = false
    @State private var lastPhoto: UIImage?
    @State private var showSaved = false

    private let yellow = Color(red: 1.0, green: 0.78, blue: 0.10)
    private let green = Color(red: 0.30, green: 0.86, blue: 0.45)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(white: 0.04).ignoresSafeArea()
                VStack(spacing: 10) {
                    topBar
                    viewfinder(geo: geo)
                    Text(hintText)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(hintColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 20)
                    zoomRow
                        .padding(.top, 2)
                    bottomBar
                        .padding(.top, 6)
                        .padding(.bottom, 6)
                }
                .padding(.top, 2)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsView(apiKey: $apiKey, model: $model)
        }
        .fullScreenCover(isPresented: $showEditor, onDismiss: { resetScan() }) {
            if let img = editorImage {
                EditorView(image: img, focalMM: camera.focalLengthMM, zoomFactor: camera.currentZoomFactor, onSaved: { saved in
                    lastPhoto = saved
                    showSaved = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        showSaved = false
                    }
                })
            }
        }
        .alert("Error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 6) {
            Button { showGrid.toggle() } label: {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(showGrid ? yellow : Color(white: 0.75))
                    .frame(width: 42, height: 42)
            }
            Button { showHorizon.toggle() } label: {
                Image(systemName: "minus")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(showHorizon ? yellow : Color(white: 0.75))
                    .frame(width: 42, height: 42)
            }
            Menu {
                ForEach(AspectRatioOption.allCases) { opt in
                    Button {
                        aspectChoice = opt
                    } label: {
                        if opt == aspectChoice {
                            Label(opt.rawValue, systemImage: "checkmark")
                        } else {
                            Text(opt.rawValue)
                        }
                    }
                }
            } label: {
                Text(aspectChoice.rawValue)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(yellow)
                    .frame(width: 52, height: 42)
                    .background(Color(white: 0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Spacer()
            Button {
                torchOn.toggle()
                camera.setTorch(torchOn)
            } label: {
                Image(systemName: torchOn ? "sun.max.fill" : "sun.max")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(torchOn ? yellow : Color(white: 0.75))
                    .frame(width: 42, height: 42)
            }
            Button { showSettings = true } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(Color(white: 0.85))
                    .frame(width: 42, height: 42)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Viewfinder

    private func viewfinder(geo: GeometryProxy) -> some View {
        let aspect = aspectChoice.ratio
        let availW = max(geo.size.width - 72, 120)
        let availH = max(geo.size.height - 280, 180)
        let w = min(availW, availH * aspect)
        let h = w / aspect
        return GeometryReader { g in
            let W = g.size.width
            let H = g.size.height
            ZStack {
                CameraPreview(session: camera.session)
                    .frame(width: W, height: H)
                    .clipped()
                if let msg = camera.statusMessage {
                    VStack(spacing: 8) {
                        Image(systemName: "video.slash")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundColor(.white.opacity(0.7))
                        Text(msg)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 24)
                }
                if showGrid {
                    Path { p in
                        p.move(to: CGPoint(x: W / 3, y: 0)); p.addLine(to: CGPoint(x: W / 3, y: H))
                        p.move(to: CGPoint(x: 2 * W / 3, y: 0)); p.addLine(to: CGPoint(x: 2 * W / 3, y: H))
                        p.move(to: CGPoint(x: 0, y: H / 3)); p.addLine(to: CGPoint(x: W, y: H / 3))
                        p.move(to: CGPoint(x: 0, y: 2 * H / 3)); p.addLine(to: CGPoint(x: W, y: 2 * H / 3))
                    }
                    .stroke(Color.white.opacity(0.35), lineWidth: 0.7)
                    .allowsHitTesting(false)
                }
                if showHorizon {
                    horizonOverlay(W: W, H: H)
                }
                guideOverlay(W: W, H: H)
                if showSaved {
                    VStack {
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(green)
                            Text("Saved to library")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color(white: 0.16))
                        .clipShape(Capsule())
                        .padding(.bottom, 12)
                    }
                    .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .frame(width: w, height: h)
    }

    private func horizonOverlay(W: CGFloat, H: CGFloat) -> some View {
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: W * 0.25, y: H / 2))
                p.addLine(to: CGPoint(x: W * 0.75, y: H / 2))
            }
            .stroke(yellow, lineWidth: 1.5)
            Path { p in
                p.move(to: CGPoint(x: W / 2, y: H / 2 - 8)); p.addLine(to: CGPoint(x: W / 2, y: H / 2 + 8))
                p.move(to: CGPoint(x: W / 2 - 8, y: H / 2)); p.addLine(to: CGPoint(x: W / 2 + 8, y: H / 2))
            }
            .stroke(green, lineWidth: 2)
        }
        .allowsHitTesting(false)
    }

    private func plusMark(_ color: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 24, height: 2)
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 2, height: 24)
        }
    }

    @ViewBuilder
    private func guideOverlay(W: CGFloat, H: CGFloat) -> some View {
        if let g = guide, phase == .guiding || phase == .framing || phase == .ready {
            let px = min(max(CGFloat(g.x), 0), 1) * W
            let py = min(max(CGFloat(g.y), 0), 1) * H
            let fw = min(max(W * 0.36, 110), W * 0.6)
            let fh = fw * 1.25
            let fx = min(max(px - fw / 2, 0), W - fw)
            let fy = min(max(py - fh / 2, 0), H - fh)
            let tx = fx + fw / 2
            let ty = fy + fh / 2
            let isReady = phase == .ready
            let color = isReady ? green : yellow
            // The plus stays at the center of the screen. The yellow square stays on screen
            // until the subject reaches this center plus.
            let plusX = W / 2
            let plusY = H / 2

            if !isReady {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(yellow, lineWidth: 3)
                    .frame(width: fw, height: fh)
                    .position(x: tx, y: ty)
                    .animation(nil, value: phase)
            }

            if phase == .guiding {
                let cx = W / 2
                let cy = H / 2
                let dx = tx - cx
                let dy = ty - cy
                let len = max(sqrt(dx * dx + dy * dy), 1)
                let ux = dx / len
                let uy = dy / len
                let start = CGPoint(x: cx + ux * 40, y: cy + uy * 40)
                let end = CGPoint(x: tx - ux * 16, y: ty - uy * 16)
                Path { p in
                    p.move(to: start)
                    p.addLine(to: end)
                }
                .stroke(yellow, style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
                Path { p in
                    p.move(to: end)
                    p.addLine(to: CGPoint(x: end.x - ux * 10 - uy * 6, y: end.y - uy * 10 + ux * 6))
                    p.move(to: end)
                    p.addLine(to: CGPoint(x: end.x - ux * 10 + uy * 6, y: end.y - uy * 10 - ux * 6))
                }
                .stroke(yellow, lineWidth: 2)
            }

            if isReady {
                Path { p in
                    p.move(to: CGPoint(x: W / 2 - W * 0.22, y: H / 2))
                    p.addLine(to: CGPoint(x: W / 2 + W * 0.22, y: H / 2))
                }
                .stroke(yellow, lineWidth: 1.5)
            }

            plusMark(color)
                .position(x: plusX, y: plusY)

            Text(isReady ? "\u{2022} \(subjectName)" : subjectName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.62))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .position(x: isReady ? W / 2 : tx, y: isReady ? H / 2 + 28 : min(fy + fh + 20, H - 16))
        }
    }

    // MARK: - Zoom row

    private var zoomChips: [CGFloat] {
        let presets: [CGFloat] = [0.5, 1.0, 2.0, 5.0]
        if presets.contains(where: { abs($0 - zoom) < 0.05 }) { return presets }
        return [0.5, 1.0, zoom, 5.0]
    }

    private var zoomRow: some View {
        HStack(spacing: 10) {
            ForEach(zoomChips.indices, id: \.self) { i in
                let z = zoomChips[i]
                let selected = abs(zoom - z) < 0.05
                Button {
                    selectZoom(z)
                } label: {
                    Text(zoomLabel(z))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(selected ? yellow : Color(white: 0.62))
                        .frame(width: 48, height: 48)
                        .background(selected ? yellow.opacity(0.20) : Color(white: 0.09))
                        .clipShape(Circle())
                }
            }
        }
    }

    private func zoomLabel(_ z: CGFloat) -> String {
        if abs(z - 0.5) < 0.05 { return ".5x" }
        if abs(z - z.rounded()) < 0.05 { return "\(Int(z.rounded()))x" }
        return String(format: "%.1fx", z)
    }

    private func selectZoom(_ z: CGFloat) {
        let clamped = min(max(z, camera.minZoom), camera.maxZoom)
        zoom = clamped
        camera.setZoom(clamped)
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack {
            Button {
                if let p = lastPhoto {
                    editorImage = p
                    showEditor = true
                }
            } label: {
                if let p = lastPhoto {
                    Image(uiImage: p)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(white: 0.13))
                        .frame(width: 52, height: 52)
                        .overlay(
                            Image(systemName: "photo")
                                .foregroundColor(Color(white: 0.4))
                        )
                }
            }
            Spacer()
            Button(action: capturePhoto) {
                ZStack {
                    Circle().fill(Color.white).frame(width: 66, height: 66)
                    Circle().stroke(Color.white, lineWidth: 3).frame(width: 78, height: 78)
                }
            }
            Spacer()
            Button(action: scanButtonTap) {
                ZStack {
                    Circle().fill(scanButtonFill).frame(width: 56, height: 56)
                    Image(systemName: scanIcon)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(scanIconColor)
                }
            }
        }
        .padding(.horizontal, 34)
    }

    private var hasKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var scanIcon: String {
        switch phase {
        case .scanning: return "xmark"
        case .ready: return "arrow.clockwise"
        default: return "sparkles"
        }
    }

    private var scanButtonFill: Color {
        switch phase {
        case .scanning: return Color(white: 0.16)
        case .ready: return Color(white: 0.16)
        default: return hasKey ? yellow : Color(white: 0.16)
        }
    }

    private var scanIconColor: Color {
        switch phase {
        case .scanning: return .white
        case .ready: return yellow
        default: return hasKey ? .black : Color(white: 0.6)
        }
    }

    // MARK: - Hint text

    private var hintText: String {
        switch phase {
        case .idle: return "Tap \u{2728} to scan a new scene"
        case .scanning: return "Finding your shot..."
        case .guiding: return moveHint
        case .framing: return "Centered \u{2014} framing up..."
        case .ready: return readyHint.isEmpty ? "capture the \(subjectName)" : readyHint
        }
    }

    private var hintColor: Color {
        switch phase {
        case .idle: return Color(white: 0.5)
        case .scanning, .guiding: return yellow
        case .framing, .ready: return green
        }
    }

    // MARK: - Aspect crop

    private func cropToAspect(_ image: UIImage, aspect: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let current = size.width / size.height
        if abs(current - aspect) < 0.01 { return image }
        var cropRect = CGRect(origin: .zero, size: size)
        if current > aspect {
            let w = size.height * aspect
            cropRect = CGRect(x: (size.width - w) / 2, y: 0, width: w, height: size.height)
        } else {
            let h = size.width / aspect
            cropRect = CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h)
        }
        guard let cg = image.cgImage else { return image }
        let sx = CGFloat(cg.width) / size.width
        let sy = CGFloat(cg.height) / size.height
        let pixelRect = CGRect(x: cropRect.origin.x * sx, y: cropRect.origin.y * sy, width: cropRect.width * sx, height: cropRect.height * sy)
        guard let cropped = cg.cropping(to: pixelRect) else { return image }
        return UIImage(cgImage: cropped)
    }

    private func captureCropped() -> UIImage? {
        guard let data = camera.captureJPEG(), let img = UIImage(data: data) else { return nil }
        return cropToAspect(img, aspect: aspectChoice.ratio)
    }

    // MARK: - Actions

    private func scanButtonTap() {
        switch phase {
        case .scanning, .guiding, .framing:
            resetScan()
        case .ready:
            resetScan()
            analyze()
        case .idle:
            analyze()
        }
    }

    private func resetScan() {
        scanToken = UUID()
        phase = .idle
        guide = nil
        moveHint = ""
        readyHint = ""
    }

    private func analyze() {
        guard hasKey else {
            error = "Add your Gemini API key in Settings first (tap the ... button)."
            return
        }
        guard let img = captureCropped(), let data = img.jpegData(compressionQuality: 0.8) else {
            error = "Camera has no frame yet. Try again in a second."
            return
        }
        phase = .scanning
        guide = nil
        let service = GeminiService(apiKey: apiKey, model: model)
        service.analyze(imageData: data) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let g):
                    beginGuide(g)
                case .failure(let e):
                    phase = .idle
                    error = e.localizedDescription
                }
            }
        }
    }

    private func beginGuide(_ g: ShotGuide) {
        guard phase == .scanning else { return }
        guide = g
        subjectName = g.subject
        let nx = CGFloat(min(max(g.x, 0.08), 0.92))
        let ny = CGFloat(min(max(g.y, 0.08), 0.92))
        let dx = nx - 0.5
        let dy = ny - 0.5
        var parts: [String] = []
        if abs(dx) > 0.08 { parts.append(dx > 0 ? "right" : "left") }
        if abs(dy) > 0.08 { parts.append(dy > 0 ? "down" : "up") }
        moveHint = parts.isEmpty ? "Stay right there" : "Move your phone " + parts.joined(separator: " & ")
        let tip = g.tip.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        readyHint = tip.isEmpty ? "capture the \(g.subject)" : tip
        phase = .guiding
        let token = UUID()
        scanToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) {
            guard scanToken == token, phase == .guiding else { return }
            withAnimation(.easeInOut(duration: 0.9)) { phase = .framing }
            let z = CGFloat(min(max(g.zoom, 1.0), Double(camera.maxZoom)))
            zoom = max(z, camera.minZoom)
            camera.rampZoom(zoom)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                guard scanToken == token, phase == .framing else { return }
                withAnimation(.easeInOut(duration: 0.2)) { phase = .ready }
            }
        }
    }

    private func capturePhoto() {
        guard let img = captureCropped() else {
            error = "Camera has no frame yet. Try again in a second."
            return
        }
        editorImage = img
        showEditor = true
    }
}

struct SettingsView: View {
    @Binding var apiKey: String
    @Binding var model: String
    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""
    @State private var modelText: String = ""

    var body: some View {
        NavigationView {
            Form {
                Section("Gemini API Key") {
                    SecureField("Paste your key", text: $text)
                }
                Section("Model") {
                    TextField("Model name", text: $modelText)
                    Text("Default: \(GeminiService.defaultModel)")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Section("Where to get a key") {
                    Link(destination: URL(string: "https://aistudio.google.com/apikey")!) {
                        HStack {
                            Text("Open Google AI Studio")
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                        }
                    }
                    Text("Sign in with your Google account, tap Create API key, and copy the key here. The free tier is enough for this app.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        apiKey = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        UserDefaults.standard.set(apiKey, forKey: "geminiApiKey")
                        let m = modelText.trimmingCharacters(in: .whitespacesAndNewlines)
                        model = m.isEmpty ? GeminiService.defaultModel : m
                        UserDefaults.standard.set(model, forKey: "geminiModel")
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .onAppear {
            text = apiKey
            modelText = model
        }
    }
}
