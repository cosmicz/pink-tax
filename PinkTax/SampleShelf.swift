import PinkTaxCore
import UIKit

/// An original diagram, never a retailer photo or a claim about live prices.
enum SampleShelf {
    static func image() -> UIImage {
        let size = CGSize(width: 1200, height: 850)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 1, green: 0.94, blue: 0.98, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for product in RehearsalCatalog.products {
                guard let box = product.box else { continue }
                let rect = CGRect(x: box.x * size.width, y: box.y * size.height,
                                  width: box.width * size.width, height: box.height * size.height)
                UIColor(red: 1, green: 0.73, blue: 1, alpha: 1).setFill()
                UIBezierPath(roundedRect: rect.insetBy(dx: 12, dy: 12), cornerRadius: 20).fill()
                let text = "\(product.brand ?? "Unknown")\n\n\(product.name)\n\n\(product.unitCount.map(String.init) ?? "?") count"
                (text as NSString).draw(in: rect.insetBy(dx: 28, dy: 50), withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 25),
                    .foregroundColor: UIColor(red: 0.25, green: 0.05, blue: 0.2, alpha: 1)
                ])
            }
            UIColor.darkGray.setFill()
            context.fill(CGRect(x: 0, y: 710, width: size.width, height: 18))
            ("SAMPLE SHELF · SIMULATED OFFERS" as NSString).draw(at: CGPoint(x: 30, y: 770), withAttributes: [
                .font: UIFont.boldSystemFont(ofSize: 26), .foregroundColor: UIColor.darkGray
            ])
        }
    }
}
