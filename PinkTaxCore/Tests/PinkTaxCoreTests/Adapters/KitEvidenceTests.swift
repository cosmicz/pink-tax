import Foundation
import Testing
@testable import PinkTaxCore

let venusKitPage = #"""
{"product":{"success":true,"data":{"isProductPage":true,"product":{"name":"Venus Extra Smooth Sensitive 5-Blade Women's Razor with 2 Razor Blade Refills and Shower Holder 2ct","description":"Reusable women's razor designed for sensitive skin, with a weighted ergonomic metal handle, five-blade cartridge, aloe-infused lubrication strip, two blade refills, and a shower holder.","brand":"Gillette Venus","sku":"80132059","price":14.99,"currency":"USD","availability":"in_stock","features":["Five-blade razor cartridge","Weighted ergonomic metal handle","Two razor blade refills included","Shower holder included"]}}},"markdown":{"data":"# Venus Extra Smooth Sensitive 5-Blade Women's Razor with 2 Razor Blade Refills and Shower Holder 2ct\nPickup at Christiana\nShip to 19702"},"cache_metadata":{"age_ms":0}}
"""#
let fusionKitPage = #"""
{"product":{"success":true,"data":{"isProductPage":true,"product":{"name":"Gillette Fusion5 Men's Razor with 2 Razor Blade Refills: Manual Power, 5 Blades, Face Application 2ct","description":"Men's manual razor with a durable handle, five anti-friction blades, a precision trimmer. Includes 2 razor blade refills; each refill provides up to 20 shaves.","brand":"Gillette","sku":"13356801","price":13.99,"currency":"USD","availability":"in_stock","features":["5 anti-friction blades","Includes 2 razor blade refills","Precision trimmer"]}}},"markdown":{"data":"# Gillette Fusion5 Men's Razor with 2 Razor Blade Refills: Manual Power, 5 Blades, Face Application 2ct\nPickup at Christiana\nShip to 19702"},"cache_metadata":{"age_ms":0}}
"""#

@Test func selectedKitContentsAreOneKitWithNamedComponents() throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    for (body,pin) in [(venusKitPage,"80132059"),(fusionKitPage,"13356801")] {
        let page = try ContextDevClient.decodePage(data:Data(body.utf8),url:URL(string:"https://www.target.com/p/-/A-"+pin)!,httpDate:nil,now:now)
        let offer = ContextOfferEvidence.offer(page:page,retailer:.target,scanned:nil)
        #expect(offer.unitCount == 1)
        #expect(offer.evidence.unitName == "starter kit")
        #expect(offer.evidence.quantityVerified)
        #expect(offer.evidence.specs?.attributes["handles"] == "1")
        #expect(offer.evidence.specs?.attributes["cartridges"] == "2")
        #expect(offer.evidence.specs?.attributes["blades"] == "5")
        #expect(offer.evidence.details.contains("handle"))
    }
}

@Test func pageBrandLineVerifiesKitWhenStructuredBrandIsMissing() throws {
    let json = venusKitPage.replacingOccurrences(of:"\"brand\":\"Gillette Venus\"",with:"\"brand\":null")
        .replacingOccurrences(of:"Pickup at Christiana",with:"[Shop all Venus](https://www.target.com/b/venus)\\nPickup at Christiana")
    let page = try ContextDevClient.decodePage(data:Data(json.utf8),url:URL(string:"https://www.target.com/p/-/A-80132059")!,httpDate:nil,now:Date())
    let product = ProductIdentity(brand:"Venus",name:"Extra Smooth Sensitive",variant:"Extra Smooth Sensitive",unitCount:1,unitName:"starter kit")
    let offer = ContextOfferEvidence.offer(page:page,retailer:.target,scanned:product)
    #expect(offer.evidence.brand == "Venus")
    #expect(offer.evidence.variantVerified)
    #expect(offer.evidence.unitName == "starter kit")
    #expect(offer.unitCount == 1)
    #expect(offer.evidence.specs?.attributes["contentsQuote"]?.contains("handle") == true)
}

@Test func cartridgeUnitsAndBodyWashCannotMasqueradeAsDisposableRazors() throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let cartridge = walgreensPage.replacingOccurrences(of:"Gillette Venus Sensitive Women's Disposable Razors 7.0 ea",with:"Razor Blade Refills for Men 4 ea")
    let bodyWash = walgreensPage.replacingOccurrences(of:"Gillette Venus Sensitive Women's Disposable Razors 7.0 ea",with:"Men's Body Wash 4 ea")
    let page = try ContextDevClient.decodePage(data:Data(cartridge.utf8),url:URL(string:"https://www.walgreens.com/store/c/refills/ID=300470053-product")!,httpDate:nil,now:now)
    let offer = ContextOfferEvidence.offer(page:page,retailer:.walgreens,scanned:nil)
    #expect(offer.evidence.unitName == "cartridge")
    #expect(offer.evidence.specs?.format == "cartridge")
    #expect(offer.unitCount == 4)
    let wash = try ContextDevClient.decodePage(data:Data(bodyWash.utf8),url:page.url,httpDate:nil,now:now)
    let washed = ContextOfferEvidence.offer(page:wash,retailer:.walgreens,scanned:nil)
    #expect(washed.evidence.unitName == nil)
    #expect(washed.evidence.specs == nil)
}

@Test func bareKitCountAndRefillOnlyPageDoNotEstablishKitContents() throws {
    #expect(TextEvidence.kitContents(in:"Razor 2ct",description:"Reusable razor 1.0 set",features:[]) == nil)
    #expect(TextEvidence.kitContents(in:"Razor refills 4ct",description:"4 cartridges compatible with a durable handle",features:[]) == nil)
    let missing = venusKitPage.replacingOccurrences(of:"with a weighted ergonomic metal handle",with:"with reusable parts")
    let page = try ContextDevClient.decodePage(data:Data(missing.utf8),url:URL(string:"https://www.target.com/p/-/A-80132059")!,httpDate:nil,now:Date())
    let offer = ContextOfferEvidence.offer(page:page,retailer:.target,scanned:nil)
    #expect(offer.evidence.quantityVerified == false)
    #expect(offer.evidence.unitName == "starter kit")
    #expect(offer.unitCount == nil)
}

@Test func kitVisionKeepsPrintedComponentsSeparateFromDisposableCount() async throws {
    let payload = shelfPayload.replacingOccurrences(of:"\"product_type\":\"disposable razor\"",with:"\"product_type\":\"razor starter kit\"")
        .replacingOccurrences(of:"\"unit_count\":12",with:"\"unit_count\":1")
        .replacingOccurrences(of:"\"count_text\":\"12ct\"",with:"\"count_text\":\"1 handle and 2 cartridges\"")
    let transport = ReplayTransport([StubReply(body:try chatReply(content:payload))])
    let identifier = OpenAIVisionIdentifier(apiKey:"fixture-token",transport:transport)
    let product = try #require(try await identifier.identify(imageData:Data([1])).first)
    #expect(product.unitCount == 1)
    #expect(product.unitName == "starter kit")
    #expect(product.specs?.attributes["handles"] == "1")
    #expect(product.specs?.attributes["cartridges"] == "2")
    let ambiguous = payload.replacingOccurrences(of:"1 handle and 2 cartridges",with:"2ct")
    let unknown = OpenAIVisionIdentifier(apiKey:"fixture-token",transport:ReplayTransport([StubReply(body:try chatReply(content:ambiguous))]))
    #expect(try await unknown.identify(imageData:Data([1])).first?.unitCount == nil)
}
