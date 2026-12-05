import Foundation
import Testing
@testable import PinkTaxCore

@Test func sameFamilySameCountSuppressesCrossBrandNominees() {
    func page(_ title: String, brand: String, id: String) -> ContextProductPage {
        ContextProductPage(product:ContextProduct(name:title,description:"Disposable razors",brand:brand,sku:id,price:8.99,currency:"USD",availability:"in_stock",features:[],targetAudience:nil),
            url:URL(string:"https://www.walgreens.com/store/c/razor/ID=\(id)-product")!,priceCents:899,observedAt:Date(),h1:title,markdown:"# \(title)")
    }
    let own = page("Schick Hydro Silk Women's Disposable Razors 2ct",brand:"Schick Hydro Silk",id:"300001")
    let same = page("Schick Men's Disposable Razors 2ct",brand:"Schick",id:"300002")
    let cross = page("BIC Men's Disposable Razors 2ct",brand:"BIC Soleil",id:"300003")
    let bigger = page("Schick Men's Disposable Razors 4ct",brand:"Schick",id:"300004")
    let scanned = ContextOfferEvidence.offer(page:own,retailer:.walgreens,scanned:nil)
    let entries = [cross,bigger,same].map { SeedCatalogue.Entry(page:$0,retailer:.walgreens) }
    #expect(SeedCatalogue.candidates(entries:entries,scanned:scanned).map(\.url) == [same.url])
    #expect(SeedCatalogue.candidates(entries:[entries[0],entries[1]],scanned:scanned).map(\.url) == [bigger.url])
    #expect(scanned.evidence.brandFamily == "schick")
    #expect(ContextOfferEvidence.offer(page:cross,retailer:.walgreens,scanned:nil).evidence.brandFamily == "bic")
    #expect(SeedCatalogue.candidates(entries:[SeedCatalogue.Entry(page:cross,retailer:.walgreens)],scanned:scanned).map(\.url) == [cross.url])
}

@Test func primaryRecallIgnoresSloganAndWrongUnquotedKitWords() throws {
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let body = walgreensPage.replacingOccurrences(of:"Gillette Venus Sensitive Women's Disposable Razors 7.0 ea",with:"Schick Hydro Silk Ultra Sensitive 5-Blade Disposable Razor for Women 2 ct")
        .replacingOccurrences(of:"Gillette Venus",with:"Schick").replacingOccurrences(of:"400692124",with:"300454931")
    let page = try ContextDevClient.decodePage(data:Data(body.utf8),url:URL(string:"https://www.walgreens.com/store/c/hydro-silk/ID=300454931-product")!,httpDate:nil,now:now)
    let identity = ProductIdentity(brand:"Schick",name:"Hydro Silk Ultra Sensitive",unitCount:2,unitName:"razor",searchQuery:"Schick Hydro Silk Ultra Sensitive razor starter kit 5 blades")
    let entry = SeedCatalogue.Entry(page:page,retailer:.walgreens)
    #expect(SeedCatalogue.primary(entries:[entry],product:identity)?.url == page.url)
    let venus = try ContextDevClient.decodePage(data:Data(walgreensPage.utf8),url:URL(string:"https://www.walgreens.com/store/c/venus/ID=300470053-product")!,httpDate:nil,now:now)
    let slogan = ProductIdentity(brand:"Gillette Venus",name:"Venus Unbeatable 3 Bladed Disposable Razor",variant:"Sensitive",unitCount:7,unitName:"razor",searchQuery:"Gillette Venus Sensitive Unbeatable 3 Bladed Disposable Razors")
    #expect(SeedCatalogue.primary(entries:[SeedCatalogue.Entry(page:venus,retailer:.walgreens)],product:slogan)?.url == venus.url)
}

@Test func seededPrimaryIsLiveVerifiedAndResolvesOnlyUnknownForm() async throws {
    let date = "Fri, 15 Jan 2027 08:00:00 GMT"
    let now = try #require(HTTPDate.parse(date))
    let body = walgreensPage.replacingOccurrences(of:"Gillette Venus Sensitive Women's Disposable Razors 7.0 ea",with:"Schick Hydro Silk Ultra Sensitive 5-Blade Disposable Razor for Women 2 ct")
        .replacingOccurrences(of:"Gillette Venus",with:"Schick").replacingOccurrences(of:"400692124",with:"300454931")
    let men = body.replacingOccurrences(of:"Schick Hydro Silk Ultra Sensitive 5-Blade Disposable Razor for Women 2 ct",with:"Schick Xtreme 5 Men's Disposable Razors 2 ct").replacingOccurrences(of:"300454931",with:"300452533")
    let store = OfferCacheStore()
    _ = try await store.mergeSeedPages(data:seedLine(body,url:"https://www.walgreens.com/store/c/hydro/ID=300454931-product",date:date)+Data([10])+seedLine(men,url:"https://www.walgreens.com/store/c/xtreme/ID=300452533-product",date:date),now:now)
    let transport = ReplayTransport([StubReply(body:body,headers:["Date":date]),StubReply(body:men,headers:["Date":date])])
    let finder = CachingOfferFinder(inner:ContextDevOfferFinder(client:ContextDevClient(apiKey:"fixture-token",transport:transport,clock:{now}),retailer:.walgreens,cache:store,clock:{now}),store:store,clock:{now})
    let identity = ProductIdentity(id:"first-photo",brand:"Schick",name:"Hydro Silk Ultra Sensitive",unitCount:2,unitName:nil,
        specs:ProductSpecs(category:"razor",format:"unknown"),box:NormalizedBox(x:0.1,y:0.2,width:0.3,height:0.4),searchQuery:"Schick Hydro Silk Ultra Sensitive razor starter kit 5 blades")
    let updates = try await collect(finder,identity)
    #expect(updates.last?.selection?.scanned?.evidence.variantVerified == true)
    #expect(updates.last?.resolvedProduct?.unitName == "razor")
    #expect(updates.last?.resolvedProduct?.unitCount == 2)
    #expect(updates.last?.resolvedProduct?.formEvidence?.source.contains("300454931") == true)
    #expect(updates.last?.resolvedProduct?.id == identity.id)
    #expect(updates.last?.resolvedProduct?.box == identity.box)
    #expect(await transport.requests.map { $0.url?.lastPathComponent } == ["scrape","scrape"])
    let again = ProductIdentity(id:"next-photo",brand:identity.brand,name:identity.name,unitCount:2,unitName:nil,specs:identity.specs,box:nil,searchQuery:identity.searchQuery)
    let cached = try await collect(finder,again)
    #expect(cached.last?.resolvedProduct?.id == "next-photo")
    #expect(cached.last?.resolvedProduct?.box == nil)
    #expect(cached.last?.resolvedProduct?.unitName == "razor")
    #expect(await transport.requests.count == 2)
}

@Test func resolvedFormCannotFillLostCountOrOverwriteKnownConflict() {
    let specs = ProductSpecs(category:"razor",format:"disposable")
    let form = ResolvedForm(count:2,unit:"razor",specs:specs,evidence:Evidence(quote:"Disposable Razors 2ct",source:"https://www.walgreens.com/p"))
    let lost = ProductIdentity(brand:"Schick",name:"Hydro Silk",unitCount:nil)
    #expect(form.applying(to:lost) == nil)
    let conflict = ProductIdentity(brand:"Schick",name:"Hydro Silk",unitCount:2,unitName:"cartridge",specs:ProductSpecs(category:"razor",format:"cartridge"))
    #expect(form.applying(to:conflict) == nil)
    let unknown = ProductIdentity(id:"photo",brand:"Schick",name:"Hydro Silk",variant:"Ultra Sensitive",unitCount:2,marketedTo:.women,audienceEvidence:Evidence(quote:"Women",source:"photo label"))
    let copy = form.applying(to:unknown)
    #expect(copy?.brand == unknown.brand)
    #expect(copy?.variant == unknown.variant)
    #expect(copy?.marketedTo == unknown.marketedTo)
    #expect(copy?.audienceEvidence == unknown.audienceEvidence)
}

@Test func primaryRecallRejectsAmbiguousSizesAndVisibleCountConflict() throws {
    let now = Date()
    let a = try ContextDevClient.decodePage(data:Data(walgreensPage.utf8),url:URL(string:"https://www.walgreens.com/store/c/venus/ID=300470053-product")!,httpDate:nil,now:now)
    let b = try ContextDevClient.decodePage(data:Data(walgreensPage.replacingOccurrences(of:"7.0 ea",with:"2 ct").replacingOccurrences(of:"400692124",with:"999").utf8),url:URL(string:"https://www.walgreens.com/store/c/venus/ID=prod6209091-product")!,httpDate:nil,now:now)
    let entries = [SeedCatalogue.Entry(page:a,retailer:.walgreens),SeedCatalogue.Entry(page:b,retailer:.walgreens)]
    let unknown = ProductIdentity(brand:"Gillette Venus",name:"Sensitive Women's Disposable Razors")
    #expect(SeedCatalogue.primary(entries:entries,product:unknown) == nil)
    let conflict = ProductIdentity(brand:"Gillette Venus",name:"Sensitive Women's Disposable Razors",unitCount:6,unitName:"razor")
    #expect(SeedCatalogue.primary(entries:entries,product:conflict) == nil)
    let unknownVariant = ProductIdentity(brand:"Gillette Venus",name:"Sensitive Women's Disposable Razors",variant:"Wolfthorn",unitCount:7,unitName:"razor")
    #expect(SeedCatalogue.primary(entries:entries,product:unknownVariant) == nil)
}

@Test func optionalResolutionFieldsDecodeLegacyAndDefaultToNil() throws {
    let original = FixtureCatalog.products[0]
    var json = try #require(JSONSerialization.jsonObject(with:JSONEncoder().encode(original)) as? [String:Any])
    json["formEvidence"] = nil
    let decoded = try JSONDecoder().decode(ProductIdentity.self,from:JSONSerialization.data(withJSONObject:json))
    #expect(decoded.formEvidence == nil)
    #expect(decoded == original)
    #expect(OfferLookupUpdate(phase:.pending).resolvedProduct == nil)
}
