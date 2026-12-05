import PinkTaxCore
import SwiftUI

struct RetailerSearchCard: View {
    let product: ProductIdentity
    let preview: RetailerListingPreview?
    let open: (URL) -> Void

    var body: some View {
        Text(product.name).font(.title2.bold())
        if let preview {
            VStack(alignment: .leading, spacing: 8) {
                Text("Possible listing at " + preview.retailer).font(.subheadline.bold())
                Text(preview.title).font(.headline)
                Text(money(preview.priceCents)).font(.headline)
                Text("Not confirmed as this pack").font(.subheadline.bold())
                Text("Online price · " + preview.observedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                Text("Check the pack size and style against your photo.").font(.subheadline)
                Button("View listing") { open(preview.url) }.buttonStyle(.borderedProminent)
            }
        } else {
            Text("We read the label. Check the retailer for this pack and its current price.")
                .font(.subheadline)
        }
        if let searchURL {
            Button("Search Walgreens for this product") { open(searchURL) }
        }
    }

    private var searchURL: URL? {
        var components = URLComponents(string: "https://www.walgreens.com/search/results.jsp")
        let name = product.name
        let query = product.brand.flatMap { name.localizedCaseInsensitiveContains($0) ? nil : $0 + " " + name } ?? name
        components?.queryItems = [URLQueryItem(name: "Ntt", value: query)]
        return components?.url
    }
}
