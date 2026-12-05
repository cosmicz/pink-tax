import Foundation

struct OpenAIClient: Sendable {
    let apiKey: String
    let model: String
    let transport: any HTTPTransport
    var reasoningEffort: String? = nil
    var temperature: Double? = nil
    var seed: Int? = nil

    func completion(prompt: String, imageData: Data? = nil, schemaName: String,
                    schema: [String: Any], maxTokens: Int) async throws -> Data {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AdapterError.missingKey("OPENAI_API_KEY") }
        var parts: [[String: Any]] = [["type":"text", "text":prompt]]
        if let imageData {
            parts.append(["type":"image_url", "image_url":["url":"data:image/jpeg;base64,\(imageData.base64EncodedString())", "detail":"high"]])
        }
        var body: [String: Any] = ["model":model, "messages":[["role":"user", "content":parts]],
            "max_completion_tokens":maxTokens,
            "response_format":["type":"json_schema", "json_schema":["name":schemaName, "strict":true, "schema":schema]]]
        if let reasoningEffort { body["reasoning_effort"] = reasoningEffort }
        if let temperature { body["temperature"] = temperature }
        if let seed { body["seed"] = seed }
        var request = URLRequest(url:URL(string:"https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField:"Authorization")
        request.setValue("application/json", forHTTPHeaderField:"Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject:body)
        let (data, response) = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else { throw AdapterError.http(status:response.statusCode, code:nil) }
        struct Reply: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String?; let refusal: String? }
                let message: Message
                let finish_reason: String?
            }
            let choices: [Choice]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from:data), let choice = reply.choices.first else { throw AdapterError.invalidResponse }
        if let refusal = choice.message.refusal, !refusal.isEmpty { throw AdapterError.refusal }
        if choice.finish_reason == "length" { throw AdapterError.truncated }
        guard let content = choice.message.content, let payload = content.data(using:.utf8) else { throw AdapterError.invalidResponse }
        return payload
    }
}

enum StrictSchema {
    static func object(_ properties: [String: Any]) -> [String: Any] {
        ["type":"object", "properties":properties, "required":properties.keys.sorted(), "additionalProperties":false]
    }
    static var string: [String: Any] { ["type":"string"] }
    static var nullableString: [String: Any] { ["type":["string", "null"]] }
    static var strings: [String: Any] { ["type":"array", "items":string] }
}
