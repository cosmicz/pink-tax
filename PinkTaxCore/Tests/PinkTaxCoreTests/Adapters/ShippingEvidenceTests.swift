import Foundation
import Testing
@testable import PinkTaxCore

let shippedPDP = "# Gillette Venus Sensitive Women's Disposable Razors 7 ea\n$16.99 $2.43/ea\nWhen ordered online\nFulfillment Delivery Options\nPickup\nOut of stock at 20321 Susan Leslie Dr, Ashburn, VA\nSame Day Delivery\nShipping\nArrives in 2-4 days\nProduct Information\n3 BLADED disposable razors."

func shippingPage(_ markdown: String) throws -> ContextProductPage {
    var json = try #require(JSONSerialization.jsonObject(with:Data(walgreensPage.utf8)) as? [String:Any])
    json["markdown"] = ["data":markdown]
    return try ContextDevClient.decodePage(data:JSONSerialization.data(withJSONObject:json),url:URL(string:"https://www.walgreens.com/store/c/venus/ID=300470053-product")!,httpDate:nil,now:Date())
}

@Test func shippedOnlineOfferNeedsBothOwnPriceAndPositiveShippingEvidence() throws {
    let page = try shippingPage(shippedPDP)
    let offer = ContextOfferEvidence.offer(page:page,retailer:.walgreens,scanned:nil)
    #expect(offer.context.fulfilment == "shipping")
    #expect(offer.context.store == nil)
    #expect(offer.context.market == "US online order")
    #expect(offer.context.seller == "Walgreens")
    #expect(offer.context.sellerBasis == .inferred)
    #expect(offer.availability.isAvailable)
    #expect(offer.priceEvidence?.quote.contains("$16.99") == true)
    #expect(offer.priceEvidence?.quote.contains("When ordered online") == true)
    #expect(offer.priceEvidence?.source == offer.evidence.source)
    #expect(offer.context.sellerEvidence?.quote == "Shipping\nArrives in 2-4 days")
    #expect(offer.context.sellerEvidence?.source == offer.evidence.source)
}

@Test(arguments:["Shipping Out of stock","Shipping Not available","Shipping\nMaybe tomorrow"])
func unavailableOrAmbiguousShippingNeverUsesPickupStockAsShipping(shipping:String) throws {
    let text = shippedPDP.replacingOccurrences(of:"Shipping\nArrives in 2-4 days",with:shipping)
        .replacingOccurrences(of:"Out of stock at",with:"**In stock at**")
    let offer = ContextOfferEvidence.offer(page:try shippingPage(text),retailer:.walgreens,scanned:nil)
    #expect(offer.context.fulfilment == "pickup")
    #expect(offer.context.store != nil)
}

@Test func anotherProductsShippingAndMismatchedPriceCannotVerifySelectedOffer() throws {
    let unrelated = shippedPDP.replacingOccurrences(of:"Shipping\nArrives in 2-4 days",with:"Shipping Out of stock")
        + "\n### Similar Products\nShipping\nArrives in 2-4 days"
    let unrelatedOffer = ContextOfferEvidence.offer(page:try shippingPage(unrelated),retailer:.walgreens,scanned:nil)
    #expect(unrelatedOffer.context.fulfilment != "shipping")
    let wrongPrice = shippedPDP.replacingOccurrences(of:"$16.99 $2.43/ea",with:"$11.49 $1.64/ea")
    let wrongOffer = ContextOfferEvidence.offer(page:try shippingPage(wrongPrice),retailer:.walgreens,scanned:nil)
    #expect(wrongOffer.context.fulfilment != "shipping")
    let missingOnline = shippedPDP.replacingOccurrences(of:"When ordered online",with:"Store price")
    let missingOffer = ContextOfferEvidence.offer(page:try shippingPage(missingOnline),retailer:.walgreens,scanned:nil)
    #expect(missingOffer.context.fulfilment != "shipping")
}

@Test func explicitSellerAndShippingDestinationOverrideInference() throws {
    let text = shippedPDP + "\nSold and shipped by Example Seller\nShip to 94103"
    let offer = ContextOfferEvidence.offer(page:try shippingPage(text),retailer:.walgreens,scanned:nil)
    #expect(offer.context.seller == "Example Seller")
    #expect(offer.context.sellerBasis == .explicit)
    #expect(offer.context.market == "US online order · Ship to 94103")
}
