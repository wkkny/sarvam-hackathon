import Foundation

/// HTTP and WebSocket access to Sarvam. All requests share one session so connections stay warm.
public struct SarvamClient: Sendable {
    static let base = URL(string: "https://api.sarvam.ai")!

    let key: String
    let session: URLSession

    public init(key: String) {
        self.key = key
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        session = URLSession(configuration: config)
    }

    /// Opens the HTTPS connection early, while the user is still speaking.
    public func warmUp() async {
        _ = try? await session.data(for: request("v2/models", timeout: 3))
    }

    /// `GET /v2/models` accepts any key, so check with the cheapest billed request instead.
    public func validateKey() async throws {
        _ = try await postJSON("v2/systemone", [
            "model": "sarvam-prism",
            "state": "ok",
            "questions": ["d": ["type": "noul", "instructions": "Is this ok?"]],
        ], timeout: 10)
    }

    func request(_ path: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: Self.base.appending(path: path), timeoutInterval: timeout)
        request.setValue(key, forHTTPHeaderField: "api-subscription-key")
        return request
    }

    func postJSON(_ path: String, _ body: [String: Any], timeout: TimeInterval) async throws -> Data {
        var request = request(path, timeout: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(request)
    }

    /// Sends a request, retrying once if Sarvam is briefly busy.
    func send(_ request: URLRequest) async throws -> Data {
        for attempt in 0... {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { return data }
            let isBudget = String(decoding: data, as: UTF8.self).contains("seat_budget_exhausted_error")
            guard attempt == 0, [429, 500, 502, 503].contains(status), !isBudget else {
                throw VoxError.status(status)
            }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw VoxError.server(0)
    }
}
