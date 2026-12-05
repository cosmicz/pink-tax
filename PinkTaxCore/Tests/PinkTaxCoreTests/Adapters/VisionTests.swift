import Foundation
import Testing
@testable import PinkTaxCore

let shelfPayload = #"""
{"readable":true,"unreadable_reason":null,"products":[{"brand":"Dealworthy","name":"Twin Blade Women's Razor","variant":"12ct","product_type":"disposable razor","unit_count":12,"count_text":"12ct","marketed_to":"women","audience_text":"Women's","search_query":"Dealworthy twin blade women's razor 12ct","counterpart_query":"Dealworthy twin blade men's razor 12ct","box":{"x":-0.1,"y":0.2,"width":0.6,"height":1.2},"confidence":0.95}]}
"""#

func chatReply(content: String, finish: String = "stop", refusal: String? = nil) throws -> String {
    let message: [String: Any] = ["content":content, "refusal":refusal as Any? ?? NSNull()]
    let body: [String: Any] = ["choices":[["message":message,"finish_reason":finish]]]
    return String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self)
}

@Test func visionSendsOneStrictSchemaRequestAndMapsEveryBox() async throws {
    let transport = ReplayTransport([StubReply(body:try chatReply(content:shelfPayload))])
    let identifier = OpenAIVisionIdentifier(apiKey:"fixture-token", transport:transport)
    let products = try await identifier.identify(imageData:Data([1,2,3]))
    #expect(products.count == 1)
    let product = try #require(products.first)
    #expect(product.name == "Twin Blade Women's Razor")
    #expect(product.unitCount == 12)
    #expect(product.searchQuery == "Dealworthy twin blade women's razor 12ct")
    #expect(product.counterpartQuery == "Dealworthy twin blade men's razor 12ct")
    #expect(product.marketedTo == .women)
    #expect(product.audienceEvidence == Evidence(quote:"Women's", source:"photo label"))
    #expect(product.box == NormalizedBox(x:0, y:0.2, width:0.5, height:0.8))
    let requests = await transport.requests
    #expect(requests.count == 1)
    let request = requests[0]
    #expect(request.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
    let json = try #require(JSONSerialization.jsonObject(with:request.httpBody!) as? [String:Any])
    #expect(json["model"] as? String == "gpt-6-luna")
    #expect(json["reasoning_effort"] as? String == "low")
    #expect(json["temperature"] == nil)
    let format = try #require(json["response_format"] as? [String:Any])
    let definition = try #require(format["json_schema"] as? [String:Any])
    #expect(definition["strict"] as? Bool == true)
    let schema = try #require(definition["schema"] as? [String:Any])
    #expect(schema["additionalProperties"] as? Bool == false)
    #expect((schema["required"] as? [String])?.sorted() == ["products","readable","unreadable_reason"])
    let messages = try #require(json["messages"] as? [[String:Any]])
    let content = try #require(messages.last?["content"] as? [[String:Any]])
    #expect(content.count == 2)
    let image = try #require(content.last?["image_url"] as? [String:String])
    #expect(image == ["url":"data:image/jpeg;base64,AQID","detail":"high"])
    #expect((content.first?["text"] as? String)?.contains("color") == true)
}

@Test func visionSupportsPrintedRazorCountAndOmitsUnconfiguredReasoning() async throws {
    let content = shelfPayload.replacingOccurrences(of:"12ct",with:"12 DISPOSABLE RAZORS")
        .replacingOccurrences(of:"\"audience_text\":\"Women's\"",with:"\"audience_text\":\"Dermatologist Tested\"")
    let transport = ReplayTransport([StubReply(body:try chatReply(content:content))])
    let identifier = OpenAIVisionIdentifier(apiKey:"fixture-token",model:"gpt-4.1",reasoningEffort:nil,transport:transport)
    let products = try await identifier.identify(imageData:Data([1]))
    #expect(products.first?.unitCount == 12)
    #expect(products.first?.marketedTo == .unknown)
    let calls = await transport.requests
    let body = try #require(JSONSerialization.jsonObject(with:calls[0].httpBody!) as? [String:Any])
    #expect(body["reasoning_effort"] == nil)
}

@Test func visionRejectsRefusalTruncationAndUnreadable() async throws {
    let replies = [try chatReply(content:"", refusal:"Cannot read"), try chatReply(content:shelfPayload, finish:"length"),
                   try chatReply(content:#"{"readable":false,"unreadable_reason":"blur","products":[]}"#),
                   try chatReply(content:#"{"readable":true,"unreadable_reason":null,"products":[]}"#)]
    let transport = ReplayTransport(replies.map { StubReply(body:$0) })
    let identifier = OpenAIVisionIdentifier(apiKey:"fixture-token", transport:transport)
    await #expect(throws:AdapterError.refusal) { _ = try await identifier.identify(imageData:Data([1])) }
    await #expect(throws:AdapterError.truncated) { _ = try await identifier.identify(imageData:Data([1])) }
    for _ in 0..<2 {
        await #expect(throws:AdapterError.unreadableImage) { _ = try await identifier.identify(imageData:Data([1])) }
    }
}

@Test func visionDropsDegenerateBoxesAndUnsupportedAudienceClaims() async throws {
    let badBox = shelfPayload.replacingOccurrences(of:"\"width\":0.6", with:"\"width\":0")
    let noQuote = shelfPayload.replacingOccurrences(of:"\"audience_text\":\"Women's\"", with:"\"audience_text\":null")
    let transport = ReplayTransport([StubReply(body:try chatReply(content:badBox)),StubReply(body:try chatReply(content:noQuote))])
    let identifier = OpenAIVisionIdentifier(apiKey:"fixture-token", transport:transport)
    await #expect(throws:AdapterError.unreadableImage) { _ = try await identifier.identify(imageData:Data([1])) }
    let products = try await identifier.identify(imageData:Data([1]))
    #expect(products.first?.marketedTo == .unknown)
    #expect(products.first?.audienceEvidence == nil)
}
