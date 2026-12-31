import SwiftUI

/// Where Auto Read kept on screen goes, from its place among the controls.
enum AutoReadPin {
    static let space = "reader"

    /// The button's center in the reader, with the reader's size it was laid out for.
    struct Slot: Equatable {
        var center = CGPoint.zero
        var reader = CGSize.zero

        init(center: CGPoint = .zero, reader: CGSize = .zero) {
            self.center = center
            self.reader = reader
        }

        init(_ geometry: GeometryProxy) {
            guard let bounds = geometry.bounds(of: .named(AutoReadPin.space)) else { return }
            center = CGPoint(x: geometry.size.width / 2 - bounds.minX, y: geometry.size.height / 2 - bounds.minY)
            reader = bounds.size
        }
    }

    /// What it glides for.
    struct Moves: Equatable {
        let inset: CGPoint?
        let onLeft: Bool
    }

    /// From the side it's on (negative: from the right) and from the bottom, to half a point.
    static func inset(of slot: Slot, onLeft: Bool) -> CGPoint? {
        guard slot.reader.width > 0, CGRect(origin: .zero, size: slot.reader).contains(slot.center) else { return nil }
        let x = onLeft ? slot.center.x : slot.center.x - slot.reader.width
        return CGPoint(x: (x * 2).rounded() / 2, y: ((slot.reader.height - slot.center.y) * 2).rounded() / 2)
    }

    static func place(_ inset: CGPoint, in reader: CGSize) -> CGPoint {
        CGPoint(x: inset.x >= 0 ? inset.x : reader.width + inset.x, y: reader.height - inset.y)
    }
}
