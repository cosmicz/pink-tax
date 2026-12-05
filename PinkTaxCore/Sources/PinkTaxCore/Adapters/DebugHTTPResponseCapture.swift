import Foundation

/// DEBUG-only caller captures retailer bodies, never headers. Logging failure cannot fail a lookup.
public actor DebugHTTPResponseCapture {
    public static let shared = DebugHTTPResponseCapture(fileURL:defaultURL)
    public static var defaultURL: URL {
        URL.applicationSupportDirectory.appendingPathComponent("PinkTax/provider-responses.jsonl")
    }
    private let fileURL: URL
    public init(fileURL: URL) { self.fileURL = fileURL }

    public func record(request: URLRequest, data: Data, response: HTTPURLResponse) {
        let authorization = request.value(forHTTPHeaderField:"Authorization") ?? ""
        let credential = authorization.hasPrefix("Bearer ") ? String(authorization.dropFirst(7)) : authorization
        func redacted(_ value: String) -> String {
            credential.isEmpty ? value : value.replacingOccurrences(of:credential,with:"<redacted>")
        }
        let row: [String:Any] = ["at":Date().timeIntervalSince1970,"url":request.url?.absoluteString ?? "",
            "status":response.statusCode,
            "request_body":redacted(request.httpBody.flatMap { String(data:$0,encoding:.utf8) } ?? ""),
            "response_body":redacted(String(data:data,encoding:.utf8) ?? "<non-UTF8 response>")]
        do {
            var line = try JSONSerialization.data(withJSONObject:row,options:.sortedKeys)
            line.append(10)
            try FileManager.default.createDirectory(at:fileURL.deletingLastPathComponent(),withIntermediateDirectories:true)
            let size = (try? FileManager.default.attributesOfItem(atPath:fileURL.path)[.size] as? Int) ?? 0
            if !FileManager.default.fileExists(atPath:fileURL.path) || size >= 8_388_608 {
                try line.write(to:fileURL,options:.atomic)
            } else {
                let handle = try FileHandle(forWritingTo:fileURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf:line)
            }
        } catch { return }
    }
}
