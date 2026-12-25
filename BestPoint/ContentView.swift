import SwiftUI
import UIKit

struct FrameNorm {
    var x: CGFloat
    var y: CGFloat
    var w: CGFloat
    var h: CGFloat
}

struct ContentView: View {
    @StateObject private var camera = CameraManager()
    @State private var frame = FrameNorm(x: 0.30, y: 0.32, w: 0.40, h: 0.30)
    @State private var zoom: CGFloat = 1.0
    @State private var apiKey: String = UserDefaults.standard.string(forKey: "geminiApiKey") ?? ""
    @State private var model: String = UserDefaults.standard.string(forKey: "geminiModel") ?? "gemini-3.8-flash"
    @State private var analyzing = false
    @State private var error: String?
    @State private var showSettings = false
    @State private var captured: UIImage?
    @State private var showPreview = false

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width
            let H = geo.size.height
            let px = frame.x * W
            let py = frame.y * H
            let pw = frame.w * W
            let ph = frame.h * H

            ZStack {
                Color.black
                CameraPreview(session: camera.session)
                    .frame(width: W, height: H)
                    .scaleEffect(zoom)
                    .clipped()

                // Rule of thirds grid
                Path { p in
                    p.move(to: CGPoint(x: W / 3, y: 0)); p.addLine(to: CGPoint(x: W / 3, y: H))
                    p.move(to: CGPoint(x: 2 * W / 3, y: 0)); p.addLine(to: CGPoint(x: 2 * W / 3, y: H))
                    p.move(to: CGPoint(x: 0, y: H / 3)); p.addLine(to: CGPoint(x: W, y: H / 3))
                    p.move(to: CGPoint(x: 0, y: 2 * H / 3)); p.addLine(to: CGPoint(x: W, y: 2 * H / 3))
                }
                .stroke(Color.white.opacity(0.35), lineWidth: 0.7)
                .allowsHitTesting(false)

                // Draggable / resizable frame
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.yellow, lineWidth: 4)
                    .frame(width: pw, height: ph)
                    .position(x: px + pw / 2, y: py + ph / 2)
                    .gesture(
                        DragGesture(coordinateSpace: .named("cam"))
                            .onChanged { v in
                                var newX = v.location.x - pw / 2
                                var newY = v.location.y - ph / 2
                                newX = min(max(newX, 0), W - pw)
                                newY = min(max(newY, 0), H - ph)
                                frame.x = newX / W
                                frame.y = newY / H
                            }
                    )

                // Resize handle (bottom-right corner)
                Circle()
                    .fill(Color.yellow)
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                    .position(x: px + pw, y: py + ph)
                    .gesture(
                        DragGesture(coordinateSpace: .named("cam"))
                            .onChanged { v in
                                let newW = max(60, v.location.x - px)
                                let newH = max(60, v.location.y - py)
                                frame.w = min(newW / W, 1 - frame.x)
                                frame.h = min(newH / H, 1 - frame.y)
                            }
                    )

                // Controls
                VStack(spacing: 14) {
                    HStack {
                        Spacer()
                        Button { showSettings = true } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.title2)
                                .foregroundColor(.white)
                                .padding(12)
                                .background(Color.black.opacity(0.4))
                                .clipShape(Circle())
                        }
                    }
                    Spacer()
                    Text(analyzing ? "Analyzing..." : "Drag the frame. Size it from the corner.")
                        .font(.footnote)
                        .foregroundColor(.yellow)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.45))
                        .clipShape(Capsule())

                    // Zoom buttons
                    HStack(spacing: 8) {
                        ForEach([1.0, 2.0, 4.0], id: \.self) { z in
                            Button {
                                zoom = CGFloat(z)
                            } label: {
                                Text("\(Int(z))x")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Color.white)
                                    .frame(width: 44, height: 40)
                                    .background(Color.black.opacity(0.55))
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle().stroke(zoom == CGFloat(z) ? Color.yellow : Color.clear, lineWidth: 2)
                                    )
                            }
                        }
                    }

                    // Bottom bar
                    HStack {
                        Button {
                            frame = FrameNorm(x: 0.30, y: 0.32, w: 0.40, h: 0.30)
                            zoom = 1.0
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.title2)
                                .foregroundColor(.white)
                                .frame(width: 52, height: 52)
                                .background(Color.black.opacity(0.45))
                                .clipShape(Circle())
                        }

                        Spacer()

                        Button(action: capture) {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 76, height: 76)
                                .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 4).padding(-6))
                        }
                        .disabled(analyzing)

                        Spacer()

                        Button(action: analyze) {
                            Image(systemName: "sparkles")
                                .font(.title2)
                                .foregroundColor(.black)
                                .frame(width: 52, height: 52)
                                .background(Color.yellow)
                                .clipShape(Circle())
                        }
                        .disabled(analyzing || apiKey.isEmpty)
                        .opacity(apiKey.isEmpty ? 0.4 : 1)
                    }
                    .padding(.horizontal, 34)
                    .padding(.bottom, 18)
                }
                .padding(.top, 12)
            }
            .coordinateSpace(name: "cam")
            .ignoresSafeArea()
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
        .sheet(isPresented: $showSettings) {
            SettingsView(apiKey: $apiKey, model: $model)
        }
        .sheet(isPresented: $showPreview) {
            if let img = captured {
                PhotoPreview(image: img, onDelete: {
                    captured = nil
                    showPreview = false
                })
            }
        }
        .alert("Error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func capture() {
        guard let data = camera.captureJPEG(), let img = UIImage(data: data) else { return }
        captured = img
        showPreview = true
    }

    private func analyze() {
        guard let data = camera.captureJPEG() else {
            error = "Camera has no frame yet. Try again in a second."
            return
        }
        analyzing = true
        let service = GeminiService(apiKey: apiKey, model: model)
        service.analyze(imageData: data) { result in
            DispatchQueue.main.async {
                analyzing = false
                switch result {
                case .success(let p):
                    let nx = CGFloat(min(max(p.x, 0), 1))
                    let ny = CGFloat(min(max(p.y, 0), 1))
                    let w = frame.w
                    let h = frame.h
                    frame.x = min(max(nx - w / 2, 0), 1 - w)
                    frame.y = min(max(ny - h / 2, 0), 1 - h)
                    zoom = 2.0
                case .failure(let e):
                    error = e.localizedDescription
                }
            }
        }
    }
}

struct PhotoPreview: View {
    let image: UIImage
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(.horizontal, 12)
                Spacer()
                HStack(spacing: 24) {
                    Button(action: onDelete) {
                        Text("Delete")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.horizontal, 28)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.15))
                            .clipShape(Capsule())
                    }
                    Button {
                        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                        dismiss()
                    } label: {
                        Text("Save")
                            .font(.headline)
                            .foregroundColor(.black)
                            .padding(.horizontal, 34)
                            .padding(.vertical, 14)
                            .background(Color.yellow)
                            .clipShape(Capsule())
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .onDisappear { }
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
                    Text("Default: gemini-3.8-flash")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Section {
                    Text("Get a free key at Google AI Studio (aistudio.google.com).")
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
                        model = m.isEmpty ? "gemini-3.8-flash" : m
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
