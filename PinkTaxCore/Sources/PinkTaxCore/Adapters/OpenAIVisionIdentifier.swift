import Foundation

public struct OpenAIVisionIdentifier: ProductIdentifier {
    private let client: OpenAIClient
    public init(apiKey: String, model: String = "gpt-6-luna", reasoningEffort: String? = "low", transport: any HTTPTransport = URLSessionTransport()) {
        client = OpenAIClient(apiKey:apiKey, model:model, transport:transport, reasoningEffort:reasoningEffort)
    }

    public func identify(imageData: Data) async throws -> [ProductIdentity] {
        guard !imageData.isEmpty else { throw AdapterError.unreadableImage }
        let data = try await client.completion(prompt:Self.prompt, imageData:imageData,
            schemaName:"shelf_products", schema:Self.schema, maxTokens:5000)
        guard let result = try? JSONDecoder().decode(Shelf.self, from:data) else { throw AdapterError.invalidResponse }
        guard result.readable else { throw AdapterError.unreadableImage }
        let products = result.products.prefix(6).compactMap { item -> ProductIdentity? in
            guard let box = Self.clamp(item.box), !item.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return nil }
            let audience = item.audience_text.flatMap { TextEvidence.audience(in:$0) }
            let supportedAudience = audience?.value.rawValue == item.marketed_to ? audience : nil
            let count = item.count_text.flatMap { TextEvidence.printedCount(in:$0) }
            let guessedKit = item.product_type.localizedCaseInsensitiveContains("kit") || item.product_type.localizedCaseInsensitiveContains("set")
            let contents = item.count_text.flatMap { TextEvidence.kitContents(in:$0,description:"",features:[]) }
            let kit = guessedKit && contents != nil
            let countVerified = kit ? 1 : count.flatMap { item.unit_count == nil || item.unit_count == $0.value ? $0.value : nil }
            let blades = TextEvidence.blades(in:item.name)
            let format = TextEvidence.format(in:item.product_type + " " + item.name)
            var attributes = blades.map { ["blades":String($0.value)] } ?? [:]
            if let contents, kit {
                attributes["handles"] = String(contents.handles.value)
                attributes["cartridges"] = String(contents.cartridges.value)
            }
            let refill = item.product_type.localizedCaseInsensitiveContains("refill") || item.product_type.localizedCaseInsensitiveContains("cartridge")
            return ProductIdentity(brand:item.brand, name:item.name, variant:item.variant,
                unitCount:countVerified, unitName:guessedKit && !kit ? nil : (kit ? "starter kit" : (refill ? "cartridge" : (item.product_type.lowercased().contains("razor") ? "razor" : nil))),
                marketedTo:supportedAudience?.value ?? .unknown,
                audienceEvidence:supportedAudience.map { Evidence(quote:$0.quote, source:"photo label") },
                specs:ProductSpecs(category:item.product_type, format:guessedKit && !kit ? "unknown" : (kit ? "starter kit" : format?.value ?? "unknown"), attributes:attributes), box:box,
                confidence:item.confidence.isFinite ? min(1, max(0, item.confidence)) : 0,
                searchQuery:item.search_query, counterpartQuery:item.counterpart_query)
        }.sorted { ($0.box?.x ?? 0) < ($1.box?.x ?? 0) }
        guard !products.isEmpty else { throw AdapterError.unreadableImage }
        return products
    }

    private static func clamp(_ box: Box) -> NormalizedBox? {
        guard [box.x,box.y,box.width,box.height].allSatisfy(\.isFinite), box.width > 0, box.height > 0 else { return nil }
        let left = min(1, max(0, box.x)), top = min(1, max(0, box.y))
        let right = min(1, max(0, box.x + box.width)), bottom = min(1, max(0, box.y + box.height))
        let result = NormalizedBox(x:left, y:top, width:right-left, height:bottom-top)
        return result.isValid ? result : nil
    }

    private static let prompt = """
    Identify at most 6 separate packages with readable front labels in this shelf subsection, left to right.
    Ignore retailer shelf labels when quoting package counts. Quote count_text and audience_text exactly
    from the front label; use null when not visible. Packaging color is never audience evidence.
    marketed_to is women or men only when the label explicitly says women's, men's, for women or for men.
    Use unknown for unreadable audience, unmarked only for a readable label with no audience marking.
    product_type describes the actual use and format. search_query identifies the exact brand and variant.
    Read the printed package count and count_text independently of the product form. If the form is not
    printed, say unknown; never infer a starter kit from icons or from seeing two razors. A two-disposable
    pack is not a kit. Preserve a printed "2 count" even when the form is unknown.
    A standalone numeral beside product-count pictograms on the pack front is a printed pack count:
    return that numeral verbatim as count_text, e.g. "2". Do not confuse blade count with pack count.
    For a handle-and-cartridge starter kit, product_type is razor starter kit and unit_count is 1 only
    when count_text quotes BOTH the printed handle count and cartridge/refill count. A bare 2ct or 1 set
    never proves kit contents. Do not count two cartridges as two disposable razors. If contents are not
    printed, form is unknown; still quote any actual printed pack count. Keep refill-only cartridges a separate product type.
    counterpart_query names the same brand's closest product for the other audience with the same type,
    blades per head and pack count, or null when unknown. Never infer an online price or invent label text.
    Boxes use fractions of the upright image with origin top-left. Include each package once.
    If labels cannot be read, return readable false and explain unreadable_reason.
    """

    private static var schema: [String: Any] {
        let box = StrictSchema.object(["x":["type":"number"], "y":["type":"number"],
            "width":["type":"number"], "height":["type":"number"]])
        let product = StrictSchema.object(["brand":StrictSchema.nullableString, "name":StrictSchema.string,
            "variant":StrictSchema.nullableString, "product_type":StrictSchema.string,
            "unit_count":["type":["integer","null"]], "count_text":StrictSchema.nullableString,
            "marketed_to":["type":"string","enum":["women","men","unmarked","unknown"]],
            "audience_text":StrictSchema.nullableString, "search_query":StrictSchema.string,
            "counterpart_query":StrictSchema.nullableString, "box":box, "confidence":["type":"number"]])
        return StrictSchema.object(["readable":["type":"boolean"], "unreadable_reason":StrictSchema.nullableString,
            "products":["type":"array", "items":product]])
    }
}

private struct Shelf: Decodable {
    let readable: Bool
    let products: [ShelfProduct]
}
private struct Box: Decodable { let x: Double; let y: Double; let width: Double; let height: Double }
private struct ShelfProduct: Decodable {
    let brand: String?
    let name: String
    let variant: String?
    let product_type: String
    let unit_count: Int?
    let count_text: String?
    let marketed_to: String
    let audience_text: String?
    let search_query: String?
    let counterpart_query: String?
    let box: Box
    let confidence: Double
}
