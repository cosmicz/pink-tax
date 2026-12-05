import PinkTaxCore
import SwiftUI

struct ShelfView: View {
    @ObservedObject var session: ShelfSession
    let image: UIImage
    var selectingRegion = false
    var isOnline = true

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.pinkInk.opacity(0.08)
                Image(uiImage: image).resizable().scaledToFit()
                    .accessibilityLabel("Frozen shelf photo")
                ForEach(session.slots) { slot in
                    if let box = slot.product.box,
                       let rect = ShelfGeometry.map(normalizedBox: CGRect(x: box.x, y: box.y, width: box.width, height: box.height),
                                                    imageSize: image.size, containerSize: geometry.size) {
                        outline(slot, rect: rect)
                    }
                }
                if selectingRegion {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { point in
                            let fitted = ShelfGeometry.imageRect(imageSize: image.size, containerSize: geometry.size)
                            guard fitted.contains(point) else { return }
                            session.cropAndRescan(at: CGPoint(x: (point.x - fitted.minX) / fitted.width,
                                                             y: (point.y - fitted.minY) / fitted.height))
                        }
                }
                if session.identifying {
                    VStack(spacing: 12) {
                        if isOnline { ProgressView().tint(Color.pinkInk) }
                        Text(isOnline ? "Reading the labels…" : "Offline · reconnect and retry").font(.headline)
                    }
                    .padding(24).background(Color.pinkPaper, in: RoundedRectangle(cornerRadius: 22))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private func outline(_ slot: ShelfSlot, rect: CGRect) -> some View {
        let style = session.outlineStyle(slot)
        return Button { session.select(slot.id) } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(style.color, style: StrokeStyle(lineWidth: style.width, dash: style.dashed ? [7, 5] : []))
                    .shadow(color: .black.opacity(0.28), radius: 1)
                if let badge = session.dealBadge(slot) {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.black).padding(4)
                        .background(Color.pinkPaper, in: RoundedRectangle(cornerRadius: 5))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(width: rect.width, height: rect.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(x: rect.midX, y: rect.midY)
        .accessibilityLabel("\(slot.product.name). \(session.outlineLabel(slot))")
    }
}

extension ShelfSession {
    func outlineStyle(_ slot: ShelfSlot) -> (color: Color, width: CGFloat, dashed: Bool) {
        let rose = Color(red: 1, green: 0.23, blue: 0.61)
        let violet = Color(red: 0.52, green: 0.17, blue: 0.92)
        guard let pair = slot.comparison else { return (rose, 3, true) }
        switch pair.presentation(at: now) {
        case .verifiedPremium:
            let strength = min(1, max(0, (pair.gap?.percent ?? 0) / 100))
            return (Color(red: 1 - 0.09 * strength, green: 0.09 * (1 - strength), blue: 0.51), 5 + 7 * strength, false)
        case .cheaper: return (violet, 5, false)
        case .equal: return (rose, 3, false)
        case .conditionalGap, .conditionalUnitGap, .conditionalUnitPrices, .saved, .historical, .unresolved:
            return (rose, 3, true)
        }
    }

    func dealBadge(_ slot: ShelfSlot) -> String? {
        guard let pair = slot.comparison else { return nil }
        switch pair.presentation(at: now) {
        case .verifiedPremium, .cheaper:
            guard let percent = pair.higherPricedPercent else { return nil }
            return percent.formatted(.number.precision(.fractionLength(0...1))) + "% gap"
        case .equal: return "Same price"
        default: return nil
        }
    }

    func outlineLabel(_ slot: ShelfSlot) -> String {
        guard let pair = slot.comparison else { return slot.phase == .completed ? "Needs evidence" : "Checking…" }
        let source = pair.scanned.map { offer in
            priceSourceLabel(retailer: offer.retailer, fulfilment: offer.context.fulfilment, store: offer.context.store)
        } ?? "website price"
        switch pair.presentation(at: now) {
        case .saved: return "Saved · " + (pair.observedAt?.formatted(date: .omitted, time: .shortened) ?? "unknown time")
        case .historical: return "History only"
        case .unresolved: return "Needs evidence"
        case .conditionalGap: return pair.differentStores ? "Different stores · website prices" : "Conditional · website prices"
        case .conditionalUnitGap: return "Different sizes · " + (pair.directionSummary ?? "Compare prices") + " per " + (pair.unitGap?.unitName ?? "unit")
        case .conditionalUnitPrices: return "Conditional fit · prices per " + (pair.unitPrices?.unitName ?? "unit")
        case .verifiedPremium:
            guard let gap = pair.gap else { return "Needs evidence" }
            return (pair.directionSummary ?? "Observed price gap") + " · " + gap.formattedPackDifference + " · " + source
        case .equal: return "Same price · " + source
        case .cheaper: return (pair.directionSummary ?? "Scanned item costs less") + " · " + source
        }
    }
}
