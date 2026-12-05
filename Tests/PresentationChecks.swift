import Foundation
import CoreGraphics

@main
struct PresentationChecks {
    static func main() {
        let image = CGSize(width: 1000, height: 500)
        let screen = CGSize(width: 400, height: 600)
        let box = CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.6)
        let rect = ShelfGeometry.imageRect(imageSize: image, containerSize: screen)
        precondition(rect == CGRect(x: 0, y: 200, width: 400, height: 200), "Letterbox offsets")
        let mapped = ShelfGeometry.map(normalizedBox: box, imageSize: image, containerSize: screen)
        precondition(abs(mapped!.minX - 100) < 0.001 && abs(mapped!.minY - 240) < 0.001 && abs(mapped!.width - 200) < 0.001 && abs(mapped!.height - 120) < 0.001, "Top-left normalized box mapping")
        let tall = ShelfGeometry.imageRect(imageSize: CGSize(width: 400, height: 800), containerSize: screen)
        precondition(tall == CGRect(x: 50, y: 0, width: 300, height: 600), "Portrait image horizontal padding")
        let clipped = ShelfGeometry.map(normalizedBox: CGRect(x: -0.1, y: 0.9, width: 0.3, height: 0.3), imageSize: image, containerSize: screen)!
        precondition(abs(clipped.width - 80) < 0.001 && abs(clipped.height - 20) < 0.001 && clipped.minX == 0, "Clips box to image")
        precondition(ShelfGeometry.map(normalizedBox: CGRect(x: 2, y: 0, width: 0.2, height: 0.2), imageSize: image, containerSize: screen) == nil, "Rejects box outside image")
        precondition(ShelfGeometry.map(normalizedBox: box, imageSize: .zero, containerSize: screen) == nil, "Rejects zero-sized image")
        let asymmetric = ShelfGeometry.map(normalizedBox: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.25), imageSize: image, containerSize: screen)!
        precondition(abs(asymmetric.minY - 220) < 0.001, "Asymmetric top-left box rejects vertical flip")
        print("PASS: seven shelf geometry checks")
    }
}
