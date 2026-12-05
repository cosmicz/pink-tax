import Foundation
import Testing
@testable import PinkTaxCore

@Test(arguments: [("12ct",12), ("4 ct",4), ("2-count pack",2), ("7 count",7), ("7.0 ea",7), ("pack of 12",12)])
func parsesPackCountWithExactQuote(text:String, expected:Int) throws {
    let result = try #require(TextEvidence.packCount(in:text))
    #expect(result.value == expected)
    #expect(result.quote == text)
}

@Test(arguments: [("Twin Blade",2), ("3-Blade",3), ("5 Blade",5), ("3 Bladed",3), ("Five blades",5)])
func parsesBladesWithExactQuote(text:String, expected:Int) throws {
    let result = try #require(TextEvidence.blades(in:text))
    #expect(result.value == expected)
    #expect(result.quote == text)
}

@Test(arguments: [("Women's",Audience.women), ("Men's",.men), ("for Women",.women), ("for Men",.men), ("Women’s",.women)])
func parsesAudienceWithWordBoundaries(text:String, expected:Audience) throws {
    let result = try #require(TextEvidence.audience(in:text))
    #expect(result.value == expected)
    #expect(result.quote == text)
}

@Test func helpersDoNotInventEvidence() {
    #expect(TextEvidence.packCount(in:"5-blade razor") == nil)
    #expect(TextEvidence.audience(in:"pink and blue packaging") == nil)
    #expect(TextEvidence.audience(in:"Women's and Men's razors") == nil)
    #expect(TextEvidence.format(in:"disposable razor")?.value == "disposable")
    #expect(TextEvidence.format(in:"refill cartridge")?.value == "cartridge")
    #expect(TextEvidence.format(in:"manual razor") == nil)
    #expect(TextEvidence.packCount(in:"1.5 ea") == nil)
    #expect(TextEvidence.blades(in:"2 blade refills") == nil)
    #expect(TextEvidence.brand(in:"Twin Blade - Dealworthy™")?.value == "Dealworthy")
    #expect(TextEvidence.brand(in:"Sensitive - up&up")?.value == "up&up")
}

@Test func productPinsUseOnlyRetailerIdentitySegments() {
    #expect(TextEvidence.productPin(URL(string:"https://www.target.com/p/pack-a-12-count-razor/-/A-555")!) == "555")
    #expect(TextEvidence.productPin(URL(string:"https://www.walgreens.com/store/c/a-12-razor/ID=300470053-product")!) == "300470053")
    #expect(TextEvidence.productPin(URL(string:"https://www.walgreens.com/store/c/razor/ID=prod6209091-product")!) == "prod6209091")
    #expect(TextEvidence.productPin(URL(string:"https://www.target.com/c/razor-A-123")!) == nil)
}

@Test func canonicalURLPreservesVariantSelectors() throws {
    let url = try #require(URL(string:"https://www.target.com/p/-/A-123?preselect=456&variant=green&utm_source=ad&criteria=x&position=1&wic=web&showOnlyQuestions=true#reviews"))
    #expect(TextEvidence.canonicalURL(url).absoluteString == "https://www.target.com/p/-/A-123?preselect=456&variant=green")
}
