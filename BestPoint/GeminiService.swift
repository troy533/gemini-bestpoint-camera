import Foundation
import UIKit

struct ShotGuide: Codable {
    let subject: String
    let tip: String
    let x: Double
    let y: Double
    let zoom: Double

    init(subject: String, x: Double, y: Double, zoom: Double, tip: String = "") {
        self.subject = subject
        self.tip = tip
        self.x = x
        self.y = y
        self.zoom = zoom
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let s = (try? c.decode(String.self, forKey: .subject)) ?? "your subject"
        self.subject = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let t = (try? c.decode(String.self, forKey: .tip)) ?? ""
        self.tip = t.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.x = (try? c.decode(Double.self, forKey: .x)) ?? 0.5
        self.y = (try? c.decode(Double.self, forKey: .y)) ?? 0.5
        self.zoom = (try? c.decode(Double.self, forKey: .zoom)) ?? 2.0
    }
}

class GeminiService {
    let apiKey: String
    let model: String

    static let defaultModel = "gemini-3.5-flash-lite"
    static let fallbackModels = ["gemini-3.6-flash", "gemini-3.8-flash"]

    private static let urlSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 40
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    init(apiKey: String, model: String = GeminiService.defaultModel) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let m = model.trimmingCharacters(in: .whitespacesAndNewlines)
        // The old default model was slow. Move anyone still on it to the fast one.
        if m.isEmpty || m == "gemini-3.8-flash" {
            self.model = GeminiService.defaultModel
        } else {
            self.model = m
        }
    }

    private var modelsToTry: [String] {
        let primary = model.isEmpty ? GeminiService.defaultModel : model
        var list = [primary]
        for m in GeminiService.fallbackModels where !list.contains(m) {
            list.append(m)
        }
        return list
    }

    // Slow thinking is the main reason a scan takes long. Use the lowest level each model allows.
    private static func thinkingLevel(for model: String) -> String {
        let m = model.lowercased()
        if m.contains("flash-lite") || m.contains("3.6-flash") { return "minimal" }
        return "low"
    }

    private static func shouldFallback(status: Int) -> Bool {
        [404, 429, 500, 502, 503, 504].contains(status)
    }

    private static func isTimeout(_ error: Error) -> Bool {
        let e = error as NSError
        return e.domain == NSURLErrorDomain && e.code == NSURLErrorTimedOut
    }

    /// Downscale the photo and compress it, so the upload stays small and fast.
    private func prepareImage(_ data: Data) -> Data {
        guard let img = UIImage(data: data) else { return data }
        let maxDim: CGFloat = 768
        let size = img.size
        guard size.width > 0, size.height > 0 else { return data }
        let scale = min(1, maxDim / max(size.width, size.height))
        var out = img
        if scale < 1 {
            let newSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
            out = renderer.image { _ in
                img.draw(in: CGRect(origin: .zero, size: newSize))
            }
        }
        return out.jpegData(compressionQuality: 0.55) ?? data
    }

    func analyze(imageData: Data, completion: @escaping (Result<ShotGuide, Error>) -> Void) {
        guard !apiKey.isEmpty else {
            completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "API key is empty. Add it in Settings."])))
            return
        }
        // Prepare the image off the main thread so the camera view stays smooth.
        DispatchQueue.global(qos: .userInitiated).async {
            let prepared = self.prepareImage(imageData)
            self.tryModels(self.modelsToTry, index: 0, imageData: prepared, completion: completion)
        }
    }

    private func tryModels(_ models: [String], index: Int, imageData: Data, completion: @escaping (Result<ShotGuide, Error>) -> Void) {
        let current = models[index]
        request(model: current, imageData: imageData, useThinking: true) { result in
            switch result {
            case .success(let guide):
                completion(.success(guide))
            case .failure(let err):
                if GeminiService.isTimeout(err) {
                    if index + 1 < models.count {
                        self.tryModels(models, index: index + 1, imageData: imageData, completion: completion)
                    } else {
                        completion(.failure(NSError(domain: "Gemini", code: NSURLErrorTimedOut, userInfo: [NSLocalizedDescriptionKey: "Gemini did not answer in time. Check your internet connection, then tap the sparkle button again."])))
                    }
                    return
                }
                let code = (err as NSError).code
                if GeminiService.shouldFallback(status: code) {
                    if index + 1 < models.count {
                        self.tryModels(models, index: index + 1, imageData: imageData, completion: completion)
                    } else {
                        let msg = code == 429
                            ? "Gemini's free limit is used up for now. Wait a minute, then tap the sparkle button again."
                            : "Google's Gemini servers are busy right now. Wait a minute, then tap the sparkle button again."
                        completion(.failure(NSError(domain: "Gemini", code: code, userInfo: [NSLocalizedDescriptionKey: msg])))
                    }
                } else {
                    completion(.failure(err))
                }
            }
        }
    }

    private func request(model: String, imageData: Data, useThinking: Bool, completion: @escaping (Result<ShotGuide, Error>) -> Void) {
        let base64 = imageData.base64EncodedString()
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)") else {
            completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad URL."])))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let prompt = "You are a photography composition coach. Look at this camera frame and pick one strong subject that would make a great photo. Return ONLY valid JSON with no markdown, in this exact shape: {\"subject\": \"2-4 word name of the subject, lowercase\", \"tip\": \"3-7 word lowercase hint that starts with capture the, like capture the reflection in the glass\", \"x\": 0.5, \"y\": 0.5, \"zoom\": 2.0}. x and y are the subject center as a fraction of the image (0.0 = left or top, 1.0 = right or bottom). zoom is a suggested camera zoom from 1.0 to 5.0 that frames the subject well. tip is one short phrase telling the person what to capture, lowercase, no quotes."
        var generationConfig: [String: Any] = [
            "responseMimeType": "application/json",
            "maxOutputTokens": 200
        ]
        if useThinking {
            generationConfig["thinkingConfig"] = ["thinkingLevel": GeminiService.thinkingLevel(for: model)]
        }
        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["text": prompt],
                    ["inline_data": ["mime_type": "image/jpeg", "data": base64]]
                ]
            ]],
            "generationConfig": generationConfig
        ]
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            completion(.failure(error))
            return
        }
        GeminiService.urlSession.dataTask(with: request) { data, response, error in
            if let error = error {
                if GeminiService.isTimeout(error) {
                    completion(.failure(NSError(domain: "Gemini", code: NSURLErrorTimedOut, userInfo: [NSLocalizedDescriptionKey: "timeout"])))
                } else {
                    let e = error as NSError
                    let msg = e.localizedDescription.isEmpty ? "Network error. Check your internet connection." : e.localizedDescription
                    completion(.failure(NSError(domain: "Gemini", code: e.code, userInfo: [NSLocalizedDescriptionKey: msg])))
                }
                return
            }
            guard let data = data else {
                completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data returned."])))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                // Some models do not accept a thinking setting. Retry once without it.
                if http.statusCode == 400, useThinking, msg.lowercased().contains("thinking") {
                    self.request(model: model, imageData: imageData, useThinking: false, completion: completion)
                    return
                }
                let friendly: String
                switch http.statusCode {
                case 400:
                    friendly = msg
                case 401, 403:
                    friendly = "The Gemini key was rejected. Check the key in Settings."
                default:
                    friendly = "HTTP \(http.statusCode)"
                }
                completion(.failure(NSError(domain: "Gemini", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: friendly])))
                return
            }
            do {
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let err = json["error"] as? [String: Any] {
                        let msg = err["message"] as? String ?? String(describing: err)
                        completion(.failure(NSError(domain: "Gemini", code: (err["code"] as? Int) ?? -1, userInfo: [NSLocalizedDescriptionKey: msg])))
                        return
                    }
                    if let candidates = json["candidates"] as? [[String: Any]],
                       let content = candidates.first?["content"] as? [String: Any],
                       let parts = content["parts"] as? [[String: Any]] {
                        let textParts = parts.compactMap { $0["text"] as? String }
                        let text = textParts.joined(separator: "")
                        if !text.isEmpty {
                            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                                .replacingOccurrences(of: "```json", with: "")
                                .replacingOccurrences(of: "```", with: "")
                            if let d = cleaned.data(using: .utf8),
                               let guide = try? JSONDecoder().decode(ShotGuide.self, from: d) {
                                completion(.success(guide))
                                return
                            }
                            if let range = cleaned.range(of: "\\{[^}]*\\}", options: .regularExpression) {
                                let sub = String(cleaned[range])
                                if let d = sub.data(using: .utf8),
                                   let guide = try? JSONDecoder().decode(ShotGuide.self, from: d) {
                                    completion(.success(guide))
                                    return
                                }
                            }
                            completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "Could not read the answer from Gemini. Tap the sparkle button again."])))
                            return
                        }
                    }
                }
                let raw = String(data: data, encoding: .utf8) ?? "<binary>"
                completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unexpected response: \(raw.prefix(300))"])))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}
