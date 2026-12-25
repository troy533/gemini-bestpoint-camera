import Foundation

struct BestPoint: Codable { let x: Double; let y: Double }

class GeminiService {
    let apiKey: String
    let model: String
    init(apiKey: String, model: String = "gemini-3.8-flash") {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model
    }

    func analyze(imageData: Data, completion: @escaping (Result<BestPoint, Error>) -> Void) {
        guard !apiKey.isEmpty else {
            completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "API key is empty. Add it in Settings."])))
            return
        }
        let base64 = imageData.base64EncodedString()
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)") else {
            completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad URL."]))); return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let prompt = "Analyze this photo. Find the single best point of interest for composition (subject or sunset horizon). Return ONLY valid JSON with no markdown: {\"x\": 0.0, \"y\": 0.0} where x and y are normalized coordinates (0.0 to 1.0, 0,0 top-left)."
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
            completion(.failure(error)); return
        }
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data else {
                completion(.failure(NSError(domain: "Gemini", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data returned."]))); return
            }
            // Surface HTTP errors
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                completion(.failure(NSError(domain: "Gemini", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode): \(msg)"])))
                return
            }
            do {
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    // Gemini error object
                    if let err = json["error"] as? [String: Any] {
                        let msg = err["message"] as? String ?? String(describing: err)
                        completion(.failure(NSError(domain: "Gemini", code: (err["code"] as? Int) ?? -1, userInfo: [NSLocalizedDescriptionKey: msg])))
                        return
                    }
                    if let candidates = json["candidates"] as? [[String: Any]],
                       let content = candidates.first?["content"] as? [String: Any],
                       let parts = content["parts"] as? [[String: Any]],
                       let text = parts.first?["text"] as? String {
                        // Extract JSON object from text robustly
                        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            .replacingOccurrences(of: "```json", with: "")
                            .replacingOccurrences(of: "```", with: "")
                        if let d = cleaned.data(using: .utf8) {
                            if let point = try? JSONDecoder().decode(BestPoint.self, from: d) {
                                completion(.success(point)); return
                            }
                        }
                        // Try to find a {...} substring
                        if let range = cleaned.range(of: "\\{[^}]*\\}", options: .regularExpression) {
                            let sub = String(cleaned[range])
                            if let d = sub.data(using: .utf8),
                               let point = try? JSONDecoder().decode(BestPoint.self, from: d) {
                                completion(.success(point)); return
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
