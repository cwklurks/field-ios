// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import SwiftUI
import UIKit

/// Focus's mark: a ring with what's left of the session as a wedge inside
/// it, emptying like a clock face as the time goes. One with no end holds a
/// dot instead. Quiet, before the address in the bar, as Private's mark is,
/// and beside the goal wherever Focus speaks.
enum FocusMark {
    enum State: Equatable {
        /// How much of the session is left, 0 to 1.
        case left(Double)
        /// Until I stop.
        case open
    }

    /// The mark's outline: the ring's stroke, and what fills inside it.
    static func paths(_ state: State, in side: CGFloat) -> (ring: UIBezierPath, fill: UIBezierPath) {
        let line = max(1.25, side * 0.11)
        let centre = CGPoint(x: side / 2, y: side / 2)
        let ring = UIBezierPath(arcCenter: centre, radius: (side - line) / 2, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
        ring.lineWidth = line
        let inner = side / 2 - line * 2
        let fill = UIBezierPath()
        switch state {
        case .open:
            fill.addArc(withCenter: centre, radius: side * 0.16, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
        case .left(let share):
            let share = min(max(share, 0), 1)
            guard share > 0 else { break }
            guard share < 1 else {
                fill.addArc(withCenter: centre, radius: inner, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
                break
            }
            // From twelve o'clock, the way a clock's hand has still to go.
            let top = -CGFloat.pi / 2
            fill.move(to: centre)
            fill.addArc(withCenter: centre, radius: inner, startAngle: top - 2 * .pi * share, endAngle: top, clockwise: true)
            fill.close()
        }
        return (ring, fill)
    }

    /// For the bar's label: drawn in the bar's muted grey, `side` points.
    static func image(_ state: State, side: CGFloat) -> UIImage {
        let size = CGSize(width: side, height: side)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let (ring, fill) = paths(state, in: side)
            UIColor.black.setStroke()
            UIColor.black.setFill()
            ring.stroke()
            fill.fill()
        }.withTintColor(Palette.UI.muted, renderingMode: .alwaysOriginal)
    }

    /// The mark as it sits in a line of text: centred on the capitals.
    static func attachment(_ state: State, beside font: UIFont) -> NSTextAttachment {
        let side = (font.pointSize * 0.74).rounded()
        let mark = NSTextAttachment(image: image(state, side: side))
        mark.bounds = CGRect(x: 0, y: ((font.capHeight - side) / 2).rounded(), width: side, height: side)
        return mark
    }
}

/// The same mark in SwiftUI, in whatever colour it's given.
struct FocusMarkView: View {
    var state: FocusMark.State
    @ScaledMetric(relativeTo: .footnote) private var side: CGFloat = 13

    var body: some View {
        let (ring, fill) = FocusMark.paths(state, in: side)
        ZStack {
            Path(ring.cgPath).stroke(lineWidth: ring.lineWidth)
            Path(fill.cgPath).fill()
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
