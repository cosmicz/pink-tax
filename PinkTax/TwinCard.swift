import PinkTaxCore
import SafariServices
import SwiftUI

struct RetailerLink: Identifiable { let url: URL; var id: String { url.absoluteString } }

struct TwinCard: View {
    @ObservedObject var session: ShelfSession
    @Environment(\.dismiss) private var dismiss
    @State private var retailerLink: RetailerLink?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let slot = session.selectedSlot, !session.isFixture, slot.phase == .completed, slot.comparison?.scanned == nil {
                    VStack(alignment: .leading, spacing: 18) {
                        RetailerSearchCard(product: slot.product, preview: slot.lookup?.listingPreview) {
                            retailerLink = RetailerLink(url: $0)
                        }
                        Button("Reframe & retry") { session.reset(); dismiss() }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(24)
                } else if let slot = session.selectedSlot {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(headline(slot)).font(.title2.bold())
                        Text(slot.product.name).font(.title3)
                        if let pair = slot.comparison {
                            if let notice = pair.crossBrandNotice { Text(notice).font(.subheadline.bold()) }
                            HStack(alignment: .top, spacing: 14) {
                                if let scanned = pair.scanned { priceSummary(scanned, label: "RETAILER LISTING", verified: verifiedPrices(pair)) }
                                if let alternative = pair.alternative { priceSummary(alternative, label: "ALTERNATIVE LISTING", verified: verifiedPrices(pair)) }
                            }
                            verdictReason(pair)
                            if let warning = pair.contextWarning {
                                Label(warning, systemImage: "mappin.and.ellipse").font(.headline)
                                if pair.presentation(at: session.now) == .conditionalGap, let gap = pair.gap {
                                    Text((pair.directionSummary ?? "Observed gap") + " · " + gap.formattedPackDifference)
                                        .font(.headline)
                                }
                            }
                            if let judgment = pair.suitability {
                                if !judgment.materialDifferences.isEmpty { Text("Differences: " + judgment.materialDifferences.joined(separator: "; ")).font(.subheadline) }
                                if !judgment.conditions.isEmpty { Text("Conditions: " + judgment.conditions.joined(separator: "; ")).font(.subheadline) }
                            }
                            if session.canSave(slot), let gap = pair.gap {
                                Text("Potential savings: \(money(gap.packDifferenceCents))")
                                    .font(.headline)
                                Button { Task { await session.saveSelected() } } label: {
                                    Label("Dodge it", systemImage: "arrow.uturn.forward").frame(maxWidth: .infinity).padding(16)
                                }
                                .buttonStyle(.plain).background(Color.pinkAccent, in: Capsule()).foregroundStyle(.white)
                            }
                            DisclosureGroup("Details & sources") {
                                if let judgment = pair.suitability { suitabilityView(judgment) }
                                if let evidence = slot.product.formEvidence {
                                    Text("Form from retailer listing").font(.caption.bold())
                                    Text(evidence.quote).font(.caption)
                                }
                                if let scanned = pair.scanned { offerView(scanned, label: "RETAILER LISTING") }
                                if let alternative = pair.alternative { offerView(alternative, label: "ALTERNATIVE LISTING") }
                            }
                        }
                        Button { session.reset(); dismiss() } label: {
                            Label("Reframe & retry", systemImage: "camera.rotate")
                        }
                        if let message = session.message { Text(message).font(.footnote.bold()) }
                        Text("Compare the selected variant, quantity and offer terms. Website prices are before shipping, tax and coupons; they do not establish local stock.")
                            .font(.caption).foregroundStyle(Color.pinkNeutral)
                    }
                    .padding(24)
                }
            }
            .background(Color.pinkBase).foregroundStyle(Color.pinkInk)
            .toolbarBackground(Color.pinkBase, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationTitle("The comparison").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .tint(Color.pinkAccent)
        .presentationBackground(Color.pinkBase)
        .onAppear { session.revalidate() }
        .sheet(item: $retailerLink) { SafariSheet(url: $0.url).ignoresSafeArea() }
    }

    private func headline(_ slot: ShelfSlot) -> String {
        guard let pair = slot.comparison else { return session.outlineLabel(slot) }
        switch pair.presentation(at: session.now) {
        case .verifiedPremium, .cheaper: return pair.directionSummary ?? session.outlineLabel(slot)
        case .equal: return "Same price"
        default: return session.outlineLabel(slot)
        }
    }

    private func priceSummary(_ offer: Offer, label: String, verified: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 9, weight: .bold))
            Text(offer.priceCents.map(money) ?? "Price unavailable")
                .font(.system(size: verified ? 29 : 21, weight: verified ? .bold : .medium, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(offer.formattedQuantity).font(.subheadline.bold())
            if let price = offer.unitPrice, let unit = offer.unitPriceUnitName {
                Text("\((price.centsPerUnit / 100).formatted(.currency(code: offer.currency)))/\(unit)").font(.caption)
            }
            Text(offer.audienceLabel).font(.caption.bold())
            if offer.evidence.marketedTo == .unmarked { Text("Not gender-marked").font(.caption) }
            Text(priceSourceLabel(retailer: offer.retailer, fulfilment: offer.context.fulfilment, store: offer.context.store)).font(.caption)
            Text(offer.observedAt.map { "Checked " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "Time unknown").font(.caption2)
            if offer.context.fulfilment.lowercased().contains("shipping") { Text("Before shipping and tax").font(.caption2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func verifiedPrices(_ pair: Comparison) -> Bool {
        switch pair.presentation(at: session.now) {
        case .verifiedPremium, .equal, .cheaper: return true
        case .conditionalGap, .conditionalUnitGap, .conditionalUnitPrices, .saved, .historical, .unresolved: return false
        }
    }

    @ViewBuilder
    private func verdictReason(_ pair: Comparison) -> some View {
        switch pair.presentation(at: session.now) {
        case .verifiedPremium: Text("Observed price gap").font(.headline)
        case .equal: Text("No price gap here. Both cost the same for the same quantity.")
        case .cheaper: Text("Your scanned item is already the lower-priced choice.")
        case .conditionalGap: Text("Conditional website price gap").font(.headline)
        case .conditionalUnitGap: Text("Different sizes. Compare the unit prices below.").font(.headline)
        case .conditionalUnitPrices: Text("Practical fit depends on the stated conditions. Compare the unit prices below.").font(.headline)
        case .saved: Text("Saved comparison. Recheck before making a choice.")
        case .historical: Text("Historical prices only. Recheck before making a choice.")
        case .unresolved:
            Text("We couldn't confirm this exact pack on Walgreens.com. Try a closer photo.")
        }
    }

    private func suitabilityView(_ judgment: SuitabilityJudgment) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if judgment.status != .insufficient, !judgment.statedUse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("For: " + judgment.statedUse).font(.headline)
            }
            Text(judgment.reason)
            if !judgment.sharedFeatures.isEmpty {
                Text("Shared: " + judgment.sharedFeatures.joined(separator: "; ")).font(.footnote)
            }
            if !judgment.materialDifferences.isEmpty {
                Text("Differences: " + judgment.materialDifferences.joined(separator: "; ")).font(.footnote)
            }
            if !judgment.conditions.isEmpty {
                Text("Conditions: " + judgment.conditions.joined(separator: "; ")).font(.footnote)
            }
        }
    }

    private func offerView(_ offer: Offer, label: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.caption2.bold()).tracking(1.2)
            Text(offer.title).font(.headline)
            Text("\(offer.formattedQuantity) · \(offer.retailer) · \(offer.context.fulfilment)").font(.footnote)
            Text(priceSourceLabel(retailer: offer.retailer, fulfilment: offer.context.fulfilment, store: offer.context.store)).font(.footnote.bold())
            if offer.context.fulfilment.lowercased().contains("shipping") {
                Text("Before shipping and tax").font(.caption)
            }
            Text(offer.context.terms).font(.footnote)
            if let store = offer.context.store { Text("Store: " + store).font(.footnote) }
            if offer.source == .manual { Text("Manual shelf observation").font(.caption.bold()) }
            Text(offer.observedAt.map { "Checked \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Observation time unknown")
                .font(.caption)
            if ["https", "http"].contains(offer.url.scheme ?? "") {
                Button { retailerLink = RetailerLink(url: offer.url) } label: {
                    Label("View retailer source", systemImage: "safari")
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pinkBase, in: RoundedRectangle(cornerRadius: 22))
    }
}

struct SafariSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
