import SwiftUI

struct ContentView: View {
    @StateObject private var camera = CameraManager()
    @State private var point: CGPoint = CGPoint(x: 0.5, y: 0.5)
    @State private var zoom: CGFloat = 1.0
    @State private var apiKey: String = UserDefaults.standard.string(forKey: "geminiApiKey") ?? ""
    @State private var analyzing = false
    @State private var error: String?
    @State private var showSettings = false

    var body: some View {
        ZStack {
            CameraPreview(session: camera.session)
                .scaleEffect(zoom)
                .gesture(MagnificationGesture().onChanged { v in
                    zoom = max(1.0, min(4.0, v))
                })
                .ignoresSafeArea()

            GeometryReader { geo in
                Circle()
                    .stroke(Color.yellow, lineWidth: 3)
                    .frame(width: 90, height: 90)
                    .position(x: point.x * geo.size.width, y: point.y * geo.size.height)
                    .gesture(DragGesture().onChanged { v in
                        let nx = min(max(v.location.x / geo.size.width, 0), 1)
                        let ny = min(max(v.location.y / geo.size.height, 0), 1)
                        point = CGPoint(x: nx, y: ny)
                    })
            }

            VStack {
                HStack {
                    Spacer()
                    Button(action: { showSettings = true }) {
                        Image(systemName: "gearshape.fill")
                            .font(.title2)
                            .foregroundColor(.white)
                            .padding(12)
                            .background(Color.black.opacity(0.4))
                            .clipShape(Circle())
                    }
                    .padding()
                }
                Spacer()
                Button(action: analyze) {
                    Text(analyzing ? "Analyzing..." : "Analyze Frame")
                        .font(.headline)
                        .foregroundColor(.black)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(Color.yellow)
                        .cornerRadius(24)
                }
                .disabled(analyzing || apiKey.isEmpty)
                .padding(.bottom, 40)
            }
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
        .sheet(isPresented: $showSettings) {
            SettingsView(apiKey: $apiKey)
        }
        .alert("Error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func analyze() {
        guard let data = camera.captureJPEG() else { return }
        analyzing = true
        let service = GeminiService(apiKey: apiKey)
        service.analyze(imageData: data) { result in
            DispatchQueue.main.async {
                analyzing = false
                switch result {
                case .success(let p):
                    point = CGPoint(x: p.x, y: p.y)
                case .failure(let e):
                    error = e.localizedDescription
                }
            }
        }
    }
}

struct SettingsView: View {
    @Binding var apiKey: String
    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""

    var body: some View {
        NavigationView {
            Form {
                Section("Gemini API Key") {
                    SecureField("Paste your key", text: $text)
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
                        apiKey = text
                        UserDefaults.standard.set(text, forKey: "geminiApiKey")
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .onAppear { text = apiKey }
    }
}
