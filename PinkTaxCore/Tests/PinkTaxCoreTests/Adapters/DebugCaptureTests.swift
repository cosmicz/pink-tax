import Foundation
import Testing
@testable import PinkTaxCore

@Test func debugResponseCaptureKeepsBodiesAndRedactsBearerEvenWhenEchoed() async throws {
    let file = temporaryCacheURL()
    defer { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
    let capture = DebugHTTPResponseCapture(fileURL:file)
    var request = URLRequest(url:URL(string:"https://api.context.dev/v1/web/search")!)
    request.httpBody = Data(#"{"query":"razor"}"#.utf8)
    request.setValue("Bearer fixture-secret",forHTTPHeaderField:"Authorization")
    let response = HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!
    await capture.record(request:request,data:Data(#"{"results":[],"echo":"fixture-secret"}"#.utf8),response:response)
    let data = try Data(contentsOf:file)
    let text = String(decoding:data,as:UTF8.self)
    #expect(!text.contains("fixture-secret"))
    #expect(!text.contains("Authorization"))
    let json = try #require(JSONSerialization.jsonObject(with:data) as? [String:Any])
    #expect((json["response_body"] as? String)?.contains("results") == true)
    #expect((json["response_body"] as? String)?.contains("<redacted>") == true)
    #expect(json["request_body"] as? String == #"{"query":"razor"}"#)
    #expect(json["status"] as? Int == 200)
}
