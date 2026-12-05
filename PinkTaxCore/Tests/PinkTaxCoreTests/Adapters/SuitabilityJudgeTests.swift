import Foundation
import Testing
@testable import PinkTaxCore

func suitabilityReply(status:String) -> String {
    """
    {"status":"\(status)","stated_use":"leg shaving","shared_features":["5 blades"],"material_differences":["different handle"],"conditions":[],"reason":"Both listings state 5 blades.","evidence":[{"product":"scanned","quote":"5 blades"},{"product":"alternative","quote":"5 blades"}]}
    """
}

@Test func longVerbatimQuotesRemainGroundedInsteadOfLosingJudgment() async throws {
    let quote = (1...28).map { "component\($0)" }.joined(separator:" ")
    let offers = judgeOffers().map { offer in
        Offer(title:offer.title,retailer:offer.retailer,sku:offer.sku,url:offer.url,priceCents:offer.priceCents,
            unitCount:offer.unitCount,availability:offer.availability,context:offer.context,observedAt:offer.observedAt,
            evidence:OfferEvidence(source:offer.evidence.source,details:quote))
    }
    let content = suitabilityReply(status:"comparable").replacingOccurrences(of:"\"quote\":\"5 blades\"",with:"\"quote\":\"\(quote)\"")
    let judge = OpenAISuitabilityJudge(apiKey:"fixture-token",transport:ReplayTransport([StubReply(body:try chatReply(content:content))]))
    let result = try await judge.judge(SuitabilityRequest(intendedUse:"unused",scanned:offers[0],alternative:offers[1]))
    #expect(result.status == .comparable)
    #expect(result.evidence.map(\.quote) == [quote,quote])
}

func judgeOffers() -> [Offer] {
    let values = FixtureCatalog.offers(for:FixtureCatalog.products[0], observedAt:Date())
    return values.map { offer in
        Offer(title:offer.title, retailer:offer.retailer, sku:offer.sku, url:offer.url, priceCents:offer.priceCents,
              unitCount:offer.unitCount, availability:offer.availability, context:offer.context, observedAt:offer.observedAt,
              evidence:OfferEvidence(brand:offer.evidence.brand, selectedVariant:offer.evidence.selectedVariant,
                  variantVerified:true, unitName:"razor", quantityVerified:true, specs:offer.evidence.specs,
                  marketedTo:offer.evidence.marketedTo, audienceEvidence:offer.evidence.audienceEvidence,
                  source:offer.evidence.source, details:"5 blades.\nPrice $16.99, save USD 5.50. Online price: 11.49 dollars.\nSavings: (14%)\nOld price [amount removed]"))
    }
}

@Test(arguments:["comparable","conditional","insufficient"])
func suitabilityJudgeIsPriceBlindAndBindsLocalKeys(status:String) async throws {
    let offers = judgeOffers()
    let request = SuitabilityRequest(intendedUse:"do-not-send-prefilled-purpose", scanned:offers[0], alternative:offers[1])
    let transport = ReplayTransport([StubReply(body:try chatReply(content:suitabilityReply(status:status)))])
    let judge = OpenAISuitabilityJudge(apiKey:"fixture-token", transport:transport)
    let result = try await judge.judge(request)
    #expect(result.status.rawValue == status)
    #expect(result.scannedKey == offers[0].suitabilityKey)
    #expect(result.alternativeKey == offers[1].suitabilityKey)
    #expect(result.sharedFeatures == ["5 blades"])
    #expect(Set(result.evidence.map(\.source)) == Set(offers.map { $0.evidence.source }))
    let calls = await transport.requests
    let body = String(decoding:calls[0].httpBody!, as:UTF8.self)
    #expect(!body.contains("16.99"))
    #expect(!body.contains("11.49"))
    #expect(!body.contains("5.50"))
    #expect(!body.contains("14%"))
    #expect(!body.contains("[amount removed]"))
    #expect(!body.contains("priceCents"))
    #expect(!body.contains("offerKey"))
    #expect(!body.contains("do-not-send-prefilled-purpose"))
    #expect(result.statedUse == "leg shaving")
    #expect(!body.contains("$"))
    #expect(body.contains("5 blades"))
    let json = try #require(JSONSerialization.jsonObject(with:calls[0].httpBody!) as? [String:Any])
    #expect(json["temperature"] as? Double == 0)
    #expect(json["seed"] as? Int == 20261204)
    #expect(json["reasoning_effort"] == nil)
}

@Test func suitabilityValidatesContiguousFragmentsFromEllipsisQuotes() async throws {
    let offers = judgeOffers().map { offer in
        Offer(title:offer.title,retailer:offer.retailer,sku:offer.sku,url:offer.url,priceCents:offer.priceCents,
            unitCount:offer.unitCount,availability:offer.availability,context:offer.context,observedAt:offer.observedAt,
            evidence:OfferEvidence(brand:offer.evidence.brand,selectedVariant:offer.evidence.selectedVariant,
                source:offer.evidence.source,details:"With a durable handle. Includes 2 razor blade refills."))
    }
    let content = suitabilityReply(status:"comparable").replacingOccurrences(of:"\"quote\":\"5 blades\"",with:"\"quote\":\"with a durable handle ... includes 2 razor blade refills\"")
    let judge = OpenAISuitabilityJudge(apiKey:"fixture-token",transport:ReplayTransport([StubReply(body:try chatReply(content:content))]))
    let result = try await judge.judge(SuitabilityRequest(intendedUse:"unused",scanned:offers[0],alternative:offers[1]))
    #expect(result.status == .comparable)
    #expect(result.evidence.count == 4)
    #expect(result.evidence.allSatisfy { !$0.quote.contains("...") })
    #expect(result.evidence.map(\.quote).contains("With a durable handle"))
    #expect(result.evidence.map(\.quote).contains("Includes 2 razor blade refills"))
}

@Test func suitabilityNormalizesQuotesAndIgnoresFillerConditions() async throws {
    let offers = judgeOffers()
    let answer = suitabilityReply(status:"comparable")
        .replacingOccurrences(of:"\"conditions\":[]",with:"\"conditions\":[\"none\",\"  \"]")
        .replacingOccurrences(of:"\"quote\":\"5 blades\"",with:"\"quote\":\"5   BLADES\"")
        .replacingOccurrences(of:"\"evidence\":[",with:"\"evidence\":[{\"product\":\"scanned\",\"quote\":\"invented claim\"},")
    let transport = ReplayTransport([StubReply(body:try chatReply(content:answer))])
    let judge = OpenAISuitabilityJudge(apiKey:"fixture-token",transport:transport)
    let result = try await judge.judge(SuitabilityRequest(intendedUse:"leg shaving",scanned:offers[0],alternative:offers[1]))
    #expect(result.status == .comparable)
    #expect(result.conditions.isEmpty)
    #expect(result.evidence.count == 2)
    #expect(result.evidence.allSatisfy { $0.quote == "5 blades" })
}

@Test func suitabilityJudgeRefusalMalformedAndUngroundedQuotesBecomeInsufficient() async throws {
    let offers = judgeOffers()
    let request = SuitabilityRequest(intendedUse:"leg shaving", scanned:offers[0], alternative:offers[1])
    let bodies = [try chatReply(content:"", refusal:"No"),try chatReply(content:"malformed"),
                  try chatReply(content:suitabilityReply(status:"comparable").replacingOccurrences(of:"5 blades", with:"made up head"))]
    let transport = ReplayTransport(bodies.map { StubReply(body:$0) })
    let judge = OpenAISuitabilityJudge(apiKey:"fixture-token", transport:transport)
    for _ in bodies {
        let result = try await judge.judge(request)
        #expect(result.status == .insufficient)
        #expect(!result.reason.isEmpty)
        #expect(result.evidence.isEmpty)
    }
}
