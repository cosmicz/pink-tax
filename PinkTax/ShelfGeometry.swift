import Foundation
import CoreGraphics

/// Boxes use a top-left origin in the upright image sent to the identifier.
enum ShelfGeometry {
    static func imageRect(imageSize: CGSize, containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else { return .zero }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (containerSize.width - size.width) / 2,
                      y: (containerSize.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    static func map(normalizedBox: CGRect, imageSize: CGSize, containerSize: CGSize) -> CGRect? {
        guard normalizedBox.origin.x.isFinite, normalizedBox.origin.y.isFinite,
              normalizedBox.width.isFinite, normalizedBox.height.isFinite,
              normalizedBox.width > 0, normalizedBox.height > 0 else { return nil }
        let fitted = imageRect(imageSize: imageSize, containerSize: containerSize)
        let clipped = normalizedBox.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !fitted.isEmpty, !clipped.isNull, !clipped.isEmpty else { return nil }
        return CGRect(x: fitted.minX + clipped.minX * fitted.width,
                      y: fitted.minY + clipped.minY * fitted.height,
                      width: clipped.width * fitted.width, height: clipped.height * fitted.height)
    }
}
