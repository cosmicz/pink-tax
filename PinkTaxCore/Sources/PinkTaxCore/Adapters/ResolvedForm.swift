import Foundation

struct ResolvedForm: Codable, Sendable {
    let count: Int
    let unit: String
    let specs: ProductSpecs
    let evidence: Evidence

    func applying(to product: ProductIdentity) -> ProductIdentity? {
        guard product.unitCount == count else { return nil }
        if let known = product.unitName, !known.isEmpty, known != unit { return nil }
        if let known = product.specs?.format, known != "unknown", known != specs.format { return nil }
        return ProductIdentity(id:product.id,brand:product.brand,name:product.name,variant:product.variant,
            unitCount:product.unitCount,unitName:unit,marketedTo:product.marketedTo,audienceEvidence:product.audienceEvidence,
            specs:specs,box:product.box,confidence:product.confidence,searchQuery:product.searchQuery,
            counterpartQuery:product.counterpartQuery,quantity:product.quantity,formEvidence:evidence)
    }
}
