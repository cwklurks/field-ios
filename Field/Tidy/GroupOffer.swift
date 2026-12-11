import FieldKit
import SwiftUI
import UIKit

/// Automatic Tidy's offer, where the stale banner sits, just over the
/// grid's row: the group's name, how many tabs it's for and their sites'
/// marks. Tapping it opens Tidy's own preview, so nothing moves unseen;
/// the cross says not now. One offer at a time, and the stale banner waits
/// its turn behind it.
struct GroupOffer: View {
    let name: String
    let tabs: [TabInfo]
    var onReview: () -> Void
    var onDismiss: () -> Void

    /// The cross was tapped: it fades where it is, then the grid takes it away.
    @State private var leaving = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onReview) {
                HStack(spacing: 10) {
                    marks
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .ramp(.label)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .accessibilityIdentifier("offer.name")
                        Text(Self.line(tabs.count))
                            .ramp(.caption)
                            .foregroundStyle(Palette.muted)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("offer.line")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Review")
                        .ramp(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 10)
                }
                .padding(.leading, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 56)
                .contentShape(.rect)
            }
            .buttonStyle(OfferPress())
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows the tabs before anything moves")
            .accessibilityIdentifier("offer.review")
            Button {
                withAnimation(Motion.quick) { leaving = true } completion: { onDismiss() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 40, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Not now")
            .accessibilityIdentifier("offer.dismiss")
        }
        .background(Palette.wash, in: .corner(Radius.card))
        .opacity(leaving ? 0 : 1)
        .accessibilityElement(children: .contain)
    }

    /// "3 tabs could be a group".
    static func line(_ count: Int) -> String {
        "\(count) tabs could be a group"
    }

    /// Up to three of the tabs' sites, each a little over the next.
    private var marks: some View {
        HStack(spacing: -8) {
            ForEach(Array(tabs.prefix(3).enumerated()), id: \.element.id) { i, tab in
                SiteMark(url: tab.url, size: 24)
                    .background(Palette.wash, in: .corner(Radius.icon(24)))
                    .padding(1.5)
                    .background(Palette.wash, in: .corner(Radius.icon(27)))
                    .zIndex(Double(3 - i))
            }
        }
        .accessibilityHidden(true)
    }

    /// For the grid, which is UIKit: a view that sizes itself to the offer.
    static func hosted(name: String, tabs: [TabInfo], onReview: @escaping () -> Void, onDismiss: @escaping () -> Void) -> UIView {
        BannerHost(GroupOffer(name: name, tabs: tabs, onReview: onReview, onDismiss: onDismiss)
            .dynamicTypeSize(...Ramp.cap), id: "offer")
    }
}

/// A banner as the grid holds it. The grid asks a banner how tall it is at
/// the grid's width, and a hosting view answers for the width it would like
/// best, so a line that wraps at large text ran out of its banner. This
/// asks SwiftUI at the width given, and has the grid ask again when the
/// answer changes.
final class BannerHost: UIView {
    private let host: UIHostingController<AnyView>

    init(_ banner: some View, id: String) {
        host = UIHostingController(rootView: AnyView(banner))
        super.init(frame: .zero)
        // Made while the grid is up, it would measure itself with the screen's safe area added.
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.accessibilityIdentifier = id
        addSubview(host.view)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: BannerHost, _: UITraitCollection) in
            self.superview?.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    private func height(at width: CGFloat) -> CGFloat {
        host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height.rounded(.up)
    }

    override func systemLayoutSizeFitting(_ target: CGSize, withHorizontalFittingPriority horizontal: UILayoutPriority,
                                          verticalFittingPriority vertical: UILayoutPriority) -> CGSize {
        CGSize(width: target.width, height: height(at: target.width))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        host.view.frame = bounds
        // Measured before it was in a window, it was measured at the wrong text size.
        if height(at: bounds.width) != bounds.height { superview?.setNeedsLayout() }
    }
}

/// Ink at 5% under a finger, in the banner's own corners on the side it fills.
private struct OfferPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background {
            UnevenRoundedRectangle(topLeadingRadius: Radius.card, bottomLeadingRadius: Radius.card, style: .continuous)
                .fill(Palette.ink.opacity(configuration.isPressed ? 0.05 : 0))
        }
    }
}

extension AutoTidy {
    /// What the grid shows over its row in place of the stale banner: a
    /// word that changes when the offer does, and its view. Asked whenever
    /// the grid opens or changes, which is also when to look for an offer.
    func banner() -> (key: String, make: () -> UIView)? {
        glance()
        guard let offer, let tabs else { return nil }
        let infos = offer.ids.compactMap { id in tabs.all.first { $0.id == id }?.info }
        return ("offer \(offer.name) \(offer.ids.count)", { [weak self] in
            GroupOffer.hosted(name: offer.name, tabs: infos,
                              onReview: { self?.review() }, onDismiss: { self?.dismiss() })
        })
    }
}

/// How a banner comes to a grid that's already up: by the quick fade. One
/// made while the grid opens comes in with its row instead.
enum GridBanner {
    static func arrive(_ banner: UIView, with row: UIView) {
        guard row.alpha == 1, banner.window != nil else { return }
        banner.alpha = 0
        SurfaceMotion.animate(.quick) { banner.alpha = 1 }
    }
}
