import Foundation
import Testing
@testable import PinkTaxCore

// Hand-written fixtures preserve the title/body distinction; these are synthetic test data.
private let venusSevenPage = #"""
{
  "product": {
    "success": true,
    "data": {
      "isProductPage": true,
      "product": {
        "name": "Women's Disposable Razor",
        "brand": "Gillette Venus",
        "sku": "400692124",
        "price": 16.99,
        "currency": "USD",
        "availability": "in_stock",
        "features": []
      }
    }
  },
  "metadata": {
    "headings": [
      {
        "level": 1,
        "text": "Gillette Venus Women's Disposable Razor, 7.0 ea"
      }
    ]
  },
  "markdown": {
    "data": "# Gillette Venus Women's Disposable Razor, 7.0 ea\nSensitive disposable razors with 3 BLADED heads. Synthetic regression copy: Unbeatable value pack."
  },
  "cache_metadata": {
    "age_ms": 0
  }
}
"""#

@Test func exactVenusSevenPrimaryUsesBodyForConsistencyAndTitleForDistinction() throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let page = try ContextDevClient.decodePage(data:Data(venusSevenPage.utf8),url:URL(string:"https://www.walgreens.com/store/c/venus/ID=300470053-product")!,httpDate:nil,now:now)
    let product = ProductIdentity(brand:"Gillette Venus",name:"Venus Sensitive",variant:"Sensitive",unitCount:7,unitName:"razor",specs:ProductSpecs(category:"razor",format:"disposable"),searchQuery:"Gillette Venus Sensitive 3-blade disposable razors 7 count")
    let entry = SeedCatalogue.Entry(page:page,retailer:.walgreens)
    #expect(SeedCatalogue.primary(entries:[entry],product:product)?.productPin == "300470053")
    let conflict = ProductIdentity(brand:product.brand,name:product.name,variant:product.variant,unitCount:6,unitName:"razor",specs:product.specs,searchQuery:product.searchQuery)
    #expect(SeedCatalogue.primary(entries:[entry],product:conflict) == nil)
}

@Test func descriptiveVenusVariantDoesNotHideUniqueBrandLineAndCount() throws {
    let page = try ContextDevClient.decodePage(data:Data(venusSevenPage.utf8),url:URL(string:"https://www.walgreens.com/store/c/venus/ID=300470053-product")!,httpDate:nil,now:Date())
    let product = ProductIdentity(brand:"Gillette Venus",name:"Venus Sensitive",variant:"Sensitive, 3-blade, with a touch of Aloe",unitCount:7,unitName:"razor",specs:ProductSpecs(category:"razor",format:"disposable"),searchQuery:"Gillette Venus Sensitive disposable razors 7 count")
    #expect(SeedCatalogue.primary(entries:[SeedCatalogue.Entry(page:page,retailer:.walgreens)],product:product)?.productPin == "300470053")
    let wrongBlades = try ContextDevClient.decodePage(data:Data(venusSevenPage.replacingOccurrences(of:"Disposable Razor",with:"5-Blade Disposable Razor").utf8),url:page.url,httpDate:nil,now:Date())
    #expect(wrongBlades.product.name.contains("5-Blade"))
    #expect(SeedCatalogue.primary(entries:[SeedCatalogue.Entry(page:wrongBlades,retailer:.walgreens)],product:product) == nil)
    #expect(!ContextOfferEvidence.confirms(product,page:wrongBlades,count:7,audience:nil,brand:"Gillette Venus"))
    let wrongPhoto = ProductIdentity(brand:product.brand,name:product.name,variant:"Sensitive, 5-blade",unitCount:7,unitName:"razor",specs:product.specs,searchQuery:product.searchQuery)
    #expect(!SeedCatalogue.bladeCountsAgree(wrongPhoto,page:page))
}

private let syntheticSchickTwoPage = #"""
{
  "product": {
    "success": true,
    "data": {
      "isProductPage": true,
      "product": {
        "name": "Ultra Sensitive 5-Blade Disposable Razor for Women",
        "brand": "Schick Hydro Silk",
        "sku": "example-schick-two",
        "price": 8.99,
        "currency": "USD",
        "availability": "in_stock",
        "features": []
      }
    }
  },
  "metadata": {
    "headings": [
      {
        "level": 1,
        "text": "Schick Hydro Silk Ultra Sensitive 5-Blade Disposable Razor for Women, 2.0 ea"
      }
    ]
  },
  "markdown": {
    "data": "# Schick Hydro Silk Ultra Sensitive 5-Blade Disposable Razor for Women, 2.0 ea\nUltra Sensitive 5-blade disposable razor 2 pack."
  },
  "cache_metadata": {
    "age_ms": 0
  }
}
"""#

@Test(arguments:["Gillette Venus Sensitive 3-blade disposable razors 7 count","Gillette Venus Unbeatable Sensitive 3-blade disposable razors, 7-count value pack"])
func alternateVenusWordingKeepsSameStrictPrimary(query:String) throws {
    let page = try ContextDevClient.decodePage(data:Data(venusSevenPage.utf8),url:URL(string:"https://www.walgreens.com/store/c/venus/ID=300470053-product")!,httpDate:nil,now:Date())
    let product = ProductIdentity(brand:"Gillette Venus",name:"Venus Sensitive",variant:"Sensitive",unitCount:7,unitName:"razor",specs:ProductSpecs(category:"razor",format:"disposable"),searchQuery:query)
    #expect(SeedCatalogue.primary(entries:[SeedCatalogue.Entry(page:page,retailer:.walgreens)],product:product)?.productPin == "300470053")
}

@Test func schickUltraSensitiveTwoPackWordingKeepsSameStrictPrimary() throws {
    let page = try ContextDevClient.decodePage(data:Data(syntheticSchickTwoPage.utf8),url:URL(string:"https://www.walgreens.com/store/c/hydro/ID=300454931-product")!,httpDate:nil,now:Date())
    let product = ProductIdentity(brand:"Schick",name:"Hydro Silk Ultra Sensitive",variant:"Ultra Sensitive",unitCount:2,unitName:nil,specs:ProductSpecs(category:"razor",format:"unknown"),searchQuery:"Schick Hydro Silk Ultra Sensitive 2 pack")
    #expect(SeedCatalogue.primary(entries:[SeedCatalogue.Entry(page:page,retailer:.walgreens)],product:product)?.productPin == "300454931")
    let repeatedVariant = ProductIdentity(brand:"Schick",name:"Hydro Silk Ultra Sensitive",variant:"Hydro Silk Ultra Sensitive",unitCount:2,unitName:"razor",specs:product.specs,searchQuery:"Schick Hydro Silk Ultra Sensitive 2 razors")
    #expect(SeedCatalogue.primary(entries:[SeedCatalogue.Entry(page:page,retailer:.walgreens)],product:repeatedVariant)?.productPin == "300454931")
}
