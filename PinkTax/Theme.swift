import PinkTaxCore
import SwiftUI

extension Color {
    static let pinkBase = Color(red: 1, green: 186.0 / 255, blue: 1)
    static let pinkPaper = pinkBase
    static let pinkInk = Color(red: 0.25, green: 0.05, blue: 0.20)
    static let pinkAccent = Color(red: 0.76, green: 0.03, blue: 0.40)
    static let pinkNeutral = Color(red: 0.40, green: 0.34, blue: 0.40)
}

func money(_ cents: Int) -> String {
    (Double(cents) / 100).formatted(.currency(code: "USD"))
}

func priceSourceLabel(retailer: String, fulfilment: String, store: String?) -> String {
    if fulfilment.lowercased().contains("shipping") {
        return retailer + ".com online price, shipping"
    }
    if fulfilment.lowercased().contains("pickup") {
        return "pickup at " + (store ?? "unknown store")
    }
    return "website price"
}

extension PriceGap {
    var formattedPackDifference: String {
        let purchase: String
        if let quantity { purchase = quantity == 1 ? unitName : "\(quantity)-count pack" }
        else if let amount { purchase = amount.text + " " + unitName + " package" }
        else { purchase = "package" }
        return "\(money(packDifferenceCents)) per \(purchase)"
    }
}

extension Offer {
    var audienceLabel: String {
        switch evidence.marketedTo {
        case .women: return "Women's listing"
        case .men: return "Men's listing"
        case .unmarked: return "Unmarked listing"
        case .unknown: return "Listing"
        }
    }

    var formattedQuantity: String {
        guard let quantity else { return "Size unverified" }
        switch quantity.kind {
        case .count: return quantity.text + " count"
        case .oz: return quantity.text + " oz net wt"
        case .flOz: return quantity.text + " fl oz"
        }
    }
}

extension Comparison {
    var crossBrandNotice: String? {
        guard let scanned, let alternative,
              let first = scanned.evidence.brandFamily, !first.isEmpty,
              let second = alternative.evidence.brandFamily, !second.isEmpty,
              first.lowercased() != second.lowercased() else { return nil }
        return "Different brands: " + (scanned.evidence.brand ?? first) + " and "
            + (alternative.evidence.brand ?? second) + ". Not the same product."
    }

    var directionSummary: String? {
        guard let higher = higherPricedOffer, let lower = lowerPricedOffer,
              let percent = higherPricedPercent else { return nil }
        return higher.audienceLabel + " costs " + percent.formatted(.number.precision(.fractionLength(1)))
            + "% more than " + lower.audienceLabel.lowercased()
    }
}
