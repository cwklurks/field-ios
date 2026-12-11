import FieldKit
import SwiftUI
import UIKit

/// The tabs closed lately, as cards: each the picture of its page where it
/// was left, as its card in the grid was. Tapping one reopens it, and the
/// page comes back to that spot (SpotMarks).
///
/// A sheet, put up from UIKit: from the bar's tabs button, held, and from
/// the grid's + held. Private's closed tabs show only while Private is on
/// screen, in its dark look, and the sheet goes when the app does.
@MainActor
enum ClosedShelf {
    /// The way in, for a menu: nil while nothing is closed.
    static func action(for tabs: Tabs, title: String = "Recently Closed") -> UIAction? {
        guard !tabs.closed.isEmpty else { return nil }
        let action = UIAction(title: title, image: UIImage(systemName: "rectangle.grid.2x2")) { [weak tabs] _ in
            if let tabs { show(tabs) }
        }
        action.accessibilityIdentifier = "closed.show"
        return action
    }

    static func show(_ tabs: Tabs) {
        guard let top, !(top is Host) else { return }
        let cards = ClosedCard.cards(tabs.closed.items)
        guard !cards.isEmpty else { return }
        let host = Host(rootView: AnyView(EmptyView()))
        host.rootView = AnyView(ClosedView(
            cards: cards,
            snapshots: tabs.snapshots,
            onOpen: { [weak host, weak tabs] card in
                // The sheet goes and the page comes back in the same moment.
                host?.dismiss(animated: true)
                if let tabs { reopen(card, in: tabs) }
            },
            onDone: { [weak host] in host?.dismiss(animated: true) }
        ).tint(Palette.ink).dynamicTypeSize(...Ramp.cap))
        host.view.backgroundColor = Palette.UI.ground
        if tabs.space != nil {
            host.overrideUserInterfaceStyle = .dark
            host.leavesWithTheApp()
        }
        if let sheet = host.sheetPresentationController {
            // A row of cards and the start of the next, or all of them.
            sheet.detents = [.medium(), .large()]
            sheet.selectedDetentIdentifier = cards.count > 2 ? .large : .medium
            sheet.prefersGrabberVisible = true
        }
        top.present(host, animated: true)
    }

    /// Back in its place among the tabs, and on screen: from the grid, its
    /// card grows into the page as any card does.
    private static func reopen(_ card: ClosedCard, in tabs: Tabs) {
        // The list may have moved on while the sheet was up.
        guard let position = tabs.closed.items.firstIndex(where: { $0.id == card.id }),
              let tab = tabs.reopen(at: position) else { return }
        if tabs.gridShown { tabs.hideGrid(selecting: tab) }
    }

    private static var top: UIViewController? {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard var top = window?.rootViewController else { return nil }
        while let next = top.presentedViewController { top = next }
        return top
    }

    final class Host: UIHostingController<AnyView> {
        private var watching: (any NSObjectProtocol)?

        /// Private's pictures don't wait on screen for whoever picks the
        /// phone up next.
        func leavesWithTheApp() {
            watching = NotificationCenter.default.addObserver(
                forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss(animated: false) }
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            if let watching { NotificationCenter.default.removeObserver(watching) }
            watching = nil
        }
    }
}

/// What a closed tab's card says: its page's title, or its site's name
/// when it had none, and the site's letter.
struct ClosedCard: Identifiable, Equatable {
    let id: UUID
    let title: String
    let letter: String?

    static func cards(_ entries: [Session.Entry]) -> [ClosedCard] {
        entries.map { entry in
            let url = URL(string: entry.url)
            let title = entry.title.isEmpty ? (Bar.host(of: url) ?? entry.url) : entry.title
            return ClosedCard(id: entry.id, title: title, letter: TabCard.letter(for: url))
        }
    }
}

struct ClosedView: View {
    let cards: [ClosedCard]
    let snapshots: Snapshots
    var onOpen: (ClosedCard) -> Void
    var onDone: () -> Void

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: GridLayout.gap, alignment: .top), count: GridLayout.columns)

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVGrid(columns: columns, spacing: GridLayout.rowGap) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                        ClosedCardView(card: card, snapshots: snapshots) { onOpen(card) }
                            .accessibilityIdentifier("closed.card.\(index)")
                    }
                }
                .padding(.horizontal, GridLayout.margin)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.ground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("closed")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Recently Closed").ramp(.heading)
                Text("Each opens where you left it.")
                    .ramp(.caption)
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            Button("Done", action: onDone)
                .buttonStyle(.plain)
                .ramp(.row)
                .fontWeight(.medium)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .accessibilityIdentifier("closed.done")
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
    }
}

/// One closed tab: the grid's card, without a ring or a close button.
private struct ClosedCardView: View {
    let card: ClosedCard
    let snapshots: Snapshots
    let open: () -> Void

    @State private var image: UIImage?
    @ScaledMetric(relativeTo: .caption2) private var badge: CGFloat = 18

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                picture
                HStack(spacing: 7) {
                    if let letter = card.letter {
                        Text(letter)
                            .ramp(.glyph)
                            .foregroundStyle(Palette.muted)
                            .frame(width: badge, height: badge)
                            .background(Palette.wash, in: .corner(Radius.icon(badge)))
                    }
                    Text(card.title)
                        .ramp(.tab)
                        .lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .contentShape(.rect)
        }
        .buttonStyle(CardPress())
        .accessibilityLabel(card.title)
        .accessibilityHint("Reopens this tab")
        .task {
            // Usually in memory already, from when it was a card in the grid.
            if let ready = snapshots.image(card.id) {
                image = ready
            } else {
                let loaded = await snapshots.load(card.id)
                withAnimation(Motion.quick) { image = loaded }
            }
        }
    }

    /// The page from its top, as wide as the card, or the site's letter
    /// when its picture is gone (iOS may clear them).
    private var picture: some View {
        Color.clear
            .aspectRatio(1 / GridLayout.aspect, contentMode: .fit)
            .overlay(alignment: .top) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    Text(card.letter ?? "")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(Palette.faint)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Palette.wash)
                }
            }
            .background(Palette.ground)
            .clipShape(.corner(Radius.card))
            .overlay(RoundedRectangle.corner(Radius.card).strokeBorder(Palette.ink.opacity(0.08), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// A card gives a little under a finger, as something about to move.
private struct CardPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}
