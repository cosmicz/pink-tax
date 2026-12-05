import Foundation
import Testing
@testable import PinkTaxCore

@Test func priceMetadataSurvivesStorageAndLegacyOffersDefaultSafely() throws {
    let old = FixtureCatalog.offers(for:FixtureCatalog.products[0],observedAt:Date())[0]
    let quote = Evidence(quote:"$16.99\nWhen ordered online",source:old.url.absoluteString)
    let offer = Offer(title:old.title,retailer:old.retailer,sku:old.sku,url:old.url,priceCents:old.priceCents,
        unitCount:old.unitCount,availability:old.availability,context:old.context,observedAt:old.observedAt,evidence:old.evidence,
        isSale:true,regularPriceCents:1999,priceEvidence:quote)
    let encoder = JSONEncoder(), decoder = JSONDecoder()
    let copy = try decoder.decode(Offer.self,from:encoder.encode(offer))
    #expect(copy.isSale)
    #expect(copy.regularPriceCents == 1999)
    #expect(copy.priceEvidence == quote)
    var json = try #require(JSONSerialization.jsonObject(with:encoder.encode(old)) as? [String:Any])
    json["isSale"] = nil; json["regularPriceCents"] = nil; json["priceEvidence"] = nil
    let legacy = try decoder.decode(Offer.self,from:JSONSerialization.data(withJSONObject:json))
    #expect(legacy.isSale == false)
    #expect(legacy.regularPriceCents == nil)
    #expect(legacy.priceEvidence == nil)
    #expect(legacy.identityKey == old.identityKey)
    #expect(legacy.suitabilityKey == old.suitabilityKey)
}
