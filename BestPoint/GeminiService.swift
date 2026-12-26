import Foundation

struct ShotGuide: Codable {
    let subject: String
    let x: Double
    let y: Double
    let zoom: Double

    init(subject: String, x: Double, y: Double, zoom: Double) {
        self.subject = subject
        self.x = x
        self.y = y
        self.zoom = zoom
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let s = (try? c.decode(String.self, forKey: .subject)) ?? "your subject"
        self.subject = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.x = (try? c.decode(Double.self, forKey: .x)) ?? 0.5
        self.y = (try? c.decode(Double.self, forKey: .y)) ?? 0.5
        self.zoom = (try? c.decode(Double.self, forKey: .zoom)) ?? 2.0
    }
}

class GeminiService {
    let apiKey: String
    let model: String

    static let fallbackModels = ["gemini-3.6-flash", "gemini-3.5-flash-lite"]

    init(apiKey: String, model: String = "gemini-3.8-flash") {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model
    }

    private var modelsToTry: [String] {
        var list = [model]
        for m in GeminiService.fallbackModels where !list.contains(m) {
            list.append(m)
        }
        return list
    }

    private static func shouldFallback(status: Int) -> Bool {
        [404, 429, 500, 502, 503, 504].contains(status)
    }

    func analyze(imageData: Data, completion: @escaping (Result<ShotGuide, Error>) -> Void) {
        guard !apiKey.isEmpty else {
            completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "API key is empty. Add it in Settings."])))
            return
        }
        tryModels(modelsToTry, index: 0, imageData: imageData, completion: completion)
    }

    private func tryModels(_ models: [String], index: Int, imageData: Data, completion: @escaping (Result<ShotGuide, Error>) -> Void) {
        let current = models[index]
        request(model: current, imageData: imageData) { result in
            switch result {
            case .success(let guide):
                completion(.success(guide))
            case .failure(let err):
                let code = (err as NSError).code
                if GeminiService.shouldFallback(status: code) {
                    if index + 1 < models.count {
                        self.tryModels(models, index: index + 1, imageData: imageData, completion: completion)
                    } else {
                        completion(.failure(NSError(domain: "Gemini", code: code, userInfo: [NSLocalizedDescriptionKey: "Google's Gemini servers are busy right now. Wait a minute, then tap the sparkle button again."])))
                    }
                } else {
                    completion(.failure(err))
                }
            }
        }
    }

    private func request(model: String, imageData: Data, completion: @escaping (Result<ShotGuide, Error>) -> Void) {
        let base64 = imageData.base64EncodedString()
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)") else {
            completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad URL."])))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let prompt = "You are a photography composition coach. Look at this camera frame and pick one strong subject that would make a great photo. Return ONLY valid JSON with no markdown, in this exact shape: {\"subject\": \"2-4 word name of the subject, lowercase\", \"x\": 0.5, \"y\": 0.5, \"zoom\": 2.0}. x and y are the subject center as a fraction of the image (0.0 = left or top, 1.0 = right or bottom). zoom is a suggested camera zoom from 1.0 to 5.0 that frames the subject well."
        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["text": prompt],
                    ["inline_data": ["mime_type": "image/jpeg", "data": base64]]
                ]
            ]]
        ]
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            completion(.failure(error))
            return
        }
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data else {
                completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data returned."])))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                completion(.failure(NSError(domain: "Gemini", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode): \(msg)"])))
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
                       let parts = content["parts"] as? [[String: Any]],
                       let text = parts.first?["text"] as? String {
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
                        completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "Could not parse point from: \(text)"])))
                        return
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
