import Foundation

private final class MapSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

func privateMapSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.timeoutIntervalForResource = 120
    config.waitsForConnectivity = false
    return URLSession(configuration: config, delegate: MapSessionDelegate(), delegateQueue: nil)
}

#if DEBUG && targetEnvironment(simulator)
// A temporary pairing file exists only in a locally built simulator preview.
// Never send an account token to the loopback helper or fall back to a cloud provider.
enum LocalMapTransport {
    static let session = privateMapSession()
    private static let pairing: String? = {
        guard let file = Bundle.main.url(forResource: "MapLoopback", withExtension: "key"),
              let value = try? String(contentsOf: file, encoding: .utf8), value.count == 64 else { return nil }
        return value
    }()
    static var enabled: Bool { pairing != nil }

    static func call<T: Decodable>(_ endpoint: String, body: Data? = nil) async throws -> T {
        guard let pairing, ["review", "reflect", "assistant"].contains(endpoint),
              let url = URL(string: "http://127.0.0.1:49657/\(endpoint)") else { throw APIError.offline }
        var request = URLRequest(url: url)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.timeoutInterval = body == nil ? 3 : 110
        request.setValue(pairing, forHTTPHeaderField: "X-Map-Session")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.offline }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
#endif
