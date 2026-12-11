import Foundation

/// What a navigation may do, until M3's guard takes over.
enum Opening {
    enum Decision: Equatable {
        /// Load it where it asked to go.
        case allow
        /// A link that asked for a new window. One tab until M2, so here.
        case sameTab
        /// A window a script opened: a popup.
        case block
        /// A window a script opened on a tap: a tab of its own, tied to the
        /// page that opened it, so a sign-in can finish.
        case window
        /// A scheme Field doesn't open (mail, phone, the App Store) yet.
        case ignore
    }

    static let schemes: Set<String> = ["http", "https", "about", "data", "blob"]

    /// `tapped`: a script's window that came with a tap. With no address
    /// yet, it's a blank one, sent somewhere after.
    static func decide(_ url: URL?, newWindow: Bool, byLink: Bool, tapped: Bool = false) -> Decision {
        if url == nil, newWindow, tapped, !byLink { return .window }
        guard let scheme = url?.scheme?.lowercased(), schemes.contains(scheme) else { return .ignore }
        guard newWindow else { return .allow }
        if byLink { return .sameTab }
        return tapped ? .window : .block
    }
}
