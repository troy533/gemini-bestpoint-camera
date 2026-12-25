import Foundation

struct BestPoint: Codable { let x: Double; let y: Double }

class GeminiService {
    let apiKey: String
    let model: String
    init(apiKey: String, model: String = "gemini-1.5-flash") {
        self.apiKey = apiKey
        self.model = model
    }

    func analyze(imageData: Data, completion: @escaping (Result<BestPoint, Error>) -> Void) {
        let base64 = imageData.base64EncodedString()
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)")!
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
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data else { completion(.failure(NSError(domain: "no data", code: -1))); return }
            do {
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let candidates = json["candidates"] as? [[String: Any]],
                   let content = candidates.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]],
                   let text = parts.first?["text"] as? String {
                    let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: "```json", with: "")
                        .replacingOccurrences(of: "```", with: "")
                    if let d = cleaned.data(using: .utf8) {
                        let point = try JSONDecoder().decode(BestPoint.self, from: d)
                        completion(.success(point))
                        return
                    }
                }
                completion(.failure(NSError(domain: "parse", code: -1)))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}
