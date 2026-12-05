import Foundation
import Testing
@testable import PinkTaxCore

// Minimal hand-written provider fixture; no page navigation, addresses or reviews.
private let minimalTargetResponse = #"""
{
  "product": {
    "success": true,
    "data": {
      "isProductPage": true,
      "product": {
        "name": "Twin Blade Women's Razor - 12ct - Dealworthy™",
        "brand": null,
        "sku": null,
        "price": 2.29,
        "currency": "USD",
        "availability": "in_stock",
        "features": [
          "Twin blade",
          "Pack of 12"
        ]
      }
    }
  },
  "metadata": {
    "canonicalUrl": "https://www.target.com/p/-/A-1003954751",
    "headings": [
      {
        "level": 1,
        "text": "Twin Blade Women's Razor - 12ct - Dealworthy™"
      }
    ]
  },
  "markdown": {
    "data": "# Twin Blade Women's Razor - 12ct - Dealworthy™\nWomen's Disposable Razors. Pack of 12 twin-blade razors."
  },
  "cache_metadata": {
    "age_ms": 671400
  }
}
"""#

@Test func reducedProviderFixtureDecodesRequiredFields() throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let page = try ContextDevClient.decodePage(data:Data(minimalTargetResponse.utf8),
        url:URL(string:"https://www.target.com/p/-/A-1003954751")!,httpDate:nil,now:now)
    #expect(page.priceCents == 229)
    #expect(page.product.name == "Twin Blade Women's Razor - 12ct - Dealworthy™")
    #expect(page.product.features?.contains("Pack of 12") == true)
    #expect(page.productPin == "1003954751")
    #expect(page.h1?.contains("12ct") == true)
    #expect(page.markdown?.contains("Women's Disposable Razors") == true)
    #expect(page.observedAt == now.addingTimeInterval(-671.4))
}
