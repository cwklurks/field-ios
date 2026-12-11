// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// A link, checked before you open it: what a cookieless visit to the page
/// ran into, read from `PageFacts` into a few words for the long-press menu.
///
/// Every signal is a guess from outside the page. Each one errs towards
/// saying nothing: a vendor's script alone isn't a wall, only its box on
/// screen is. A bot check is the check failing, never a wall of the page's.
public struct LinkVerdict: Equatable, Sendable {
    public enum Finding: Equatable, Sendable {
        /// The check didn't get a fair look: a bot check, an error, a timeout.
        case unchecked
        case missing
        case signIn
        case paywall
        /// A paywall that counts articles: a first visit usually gets in.
        case metered
        case cookieWall
        /// A consent banner you can scroll past.
        case cookies
        case heavy(bytes: Int)
        case trackers(Int)
        case clear
    }

    /// How the menu draws it.
    public enum Tone: Equatable, Sendable {
        case caution, clear, note, quiet
    }

    /// Most important first. A failed check is the only finding.
    public let findings: [Finding]

    public static let couldntCheck = LinkVerdict(findings: [.unchecked])

    /// At most two findings, so it stays one short line.
    public var phrases: [String] {
        findings.prefix(2).map(Self.words)
    }

    public var text: String {
        phrases.joined(separator: " · ")
    }

    public var tone: Tone {
        switch findings.first {
        case .unchecked, nil: .quiet
        case .clear: .clear
        case .heavy, .trackers: .note
        default: .caution
        }
    }

    init(findings: [Finding]) {
        self.findings = findings
    }

    /// `site` turns a host into its registrable domain, to tell the page's
    /// own requests from third parties'.
    public init(_ facts: PageFacts, site: (String) -> String = GuardRules.bundled.site(of:)) {
        if Self.botCheck(facts) {
            self.init(findings: [.unchecked])
            return
        }
        switch facts.status ?? 200 {
        case 404, 410:
            self.init(findings: [.missing])
            return
        case 401:
            self.init(findings: [.signIn])
            return
        case 400...:
            self.init(findings: [.unchecked])
            return
        default: break
        }
        var findings: [Finding] = []
        if Self.signIn(facts) { findings.append(.signIn) }
        if let paywall = Self.paywall(facts) { findings.append(paywall) }
        if let cookies = Self.cookies(facts) { findings.append(cookies) }
        let heavy = facts.bytes >= Self.heavyBytes
        if findings.isEmpty, !heavy { findings.append(.clear) }
        if heavy { findings.append(.heavy(bytes: facts.bytes)) }
        let trackers = Self.trackers(facts, site: site)
        if trackers > 0 { findings.append(.trackers(trackers)) }
        self.init(findings: findings)
    }

    /// Five times the median phone page (HTTP Archive puts it near 2.5 MB),
    /// rounded down: heavy enough to notice on a phone plan.
    static let heavyBytes = 5_000_000

    static func words(_ finding: Finding) -> String {
        switch finding {
        case .unchecked: "Couldn't check"
        case .missing: "Page not found"
        case .signIn: "Asks you to sign in"
        case .paywall: "Paywall"
        case .metered: "Metered paywall"
        case .cookieWall: "Cookie wall"
        case .cookies: "Asks about cookies"
        case .heavy(let bytes): "Heavy: \(megabytes(bytes))"
        case .trackers(let count): count == 1 ? "1 tracker blocked" : "\(count) trackers blocked"
        case .clear: "Looks clear"
        }
    }

    /// One decimal under 10 MB, unless it's whole; whole above.
    static func megabytes(_ bytes: Int) -> String {
        let mb = Double(bytes) / 1_000_000
        if mb >= 10 { return "\(Int(mb.rounded())) MB" }
        let tenths = (mb * 10).rounded() / 10
        return tenths == tenths.rounded() ? "\(Int(tenths)) MB" : String(format: "%.1f MB", tenths)
    }

    // MARK: Bot checks

    static let challengeTitles: Set<String> = [
        "just a moment...", "just a moment…", "attention required! | cloudflare", "verifying you are human",
        "please verify you are a human", "security check", "ddos-guard", "one more step",
    ]
    static let challengeHosts = ["challenges.cloudflare.com", "captcha-delivery.com", "hcaptcha.com", "perimeterx.net"]
    static let challengeMarkers: [[String]] = [["px", "captcha"], ["cf", "challenge"], ["challenge", "form"], ["cf", "chl"]]

    /// A gate that wants a person, not a page: Cloudflare's, DataDome's,
    /// PerimeterX's. Their scripts can sit in an ordinary form, so on their
    /// own they count only on a nearly empty page.
    static func botCheck(_ facts: PageFacts) -> Bool {
        if facts.headers["cf-mitigated"]?.lowercased() == "challenge" { return true }
        if challengeTitles.contains(facts.title.trimmingCharacters(in: .whitespaces).lowercased()) { return true }
        guard facts.words < 150 else { return false }
        return facts.scriptHosts.contains { host in challengeHosts.contains { within(host, $0) } }
            || facts.markers.contains { marker in challengeMarkers.contains { has(marker, $0) } }
    }

    // MARK: Sign-in

    static let signInPaths: Set<String> = [
        "login", "log-in", "log_in", "logon", "signin", "sign-in", "sign_in", "authwall", "sso", "auth", "oauth",
        "authorize", "signup", "sign-up",
    ]
    static let signInHosts: Set<String> = ["login", "signin", "auth", "accounts", "sso", "id", "idmsa", "appleid"]

    static func signIn(_ facts: PageFacts) -> Bool {
        if let final = facts.final {
            let parts = final.path().lowercased().split(separator: "/").map(String.init)
            if parts.contains(where: signInPaths.contains) { return true }
            if let host = final.host()?.lowercased(), host != facts.requested?.host()?.lowercased(),
               let first = host.split(separator: ".").first, signInHosts.contains(String(first)) {
                return true
            }
        }
        return facts.passwordFields > 0 && facts.words < 300
    }

    // MARK: Paywalls

    static let paywallMarkers: [[String]] = [
        ["paywall"], ["regwall"], ["tp", "modal"], ["tp", "backdrop"], ["poool"], ["pelcro"], ["zephr"], ["laterpay"],
    ]

    static func paywall(_ facts: PageFacts) -> Finding? {
        let tier = facts.contentTier?.lowercased()
        if tier == "locked" { return .paywall }
        let notFree = facts.jsonLD.contains { text in
            guard let data = text.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) else { return false }
            return notFreeAnywhere(json)
        }
        if notFree { return tier == "metered" ? .metered : .paywall }
        if facts.markers.contains(where: { marker in paywallMarkers.contains { has(marker, $0) } }) { return .paywall }
        return nil
    }

    /// `isAccessibleForFree: false` (or "False") anywhere in the graph.
    static func notFreeAnywhere(_ json: Any) -> Bool {
        if let object = json as? [String: Any] {
            if let free = object["isAccessibleForFree"] {
                if let free = free as? NSNumber, CFGetTypeID(free) == CFBooleanGetTypeID(), !free.boolValue { return true }
                if let free = free as? String, free.lowercased() == "false" { return true }
            }
            return object.values.contains(where: notFreeAnywhere)
        }
        if let array = json as? [Any] { return array.contains(where: notFreeAnywhere) }
        return false
    }

    // MARK: Cookies

    static let consentHosts = [
        "cookielaw.org", "onetrust.com", "privacy-center.org", "consensu.org", "cmp.inmobi.com", "privacy-mgmt.com",
        "cookiebot.com", "usercentrics.eu", "trustarc.com", "consentmanager.net", "fundingchoicesmessages.google.com",
        "iubenda.com", "cookieyes.com", "termly.io",
    ]
    /// Consent platforms' own containers.
    static let consentMarkers: [[String]] = [
        ["onetrust"], ["optanon"], ["didomi"], ["qc", "cmp2"], ["sp", "message", "container"], ["cybotcookiebotdialog"],
        ["usercentrics"], ["truste"], ["cmpbox"], ["fc", "consent"], ["iubenda", "cs"], ["cky", "consent"], ["termly"],
    ]
    /// Words a homemade consent overlay goes by.
    static let consentWords: Set<String> = ["consent", "gdpr", "cookie", "cookies", "cmp"]

    static func cookies(_ facts: PageFacts) -> Finding? {
        func platform(_ marker: String) -> Bool { consentMarkers.contains { has(marker, $0) } }
        func consent(_ marker: String) -> Bool { platform(marker) || !consentWords.isDisjoint(with: tokens(marker)) }
        let shown = facts.markers.contains(where: platform)
        let present = shown || facts.frames.contains { $0.lowercased() == "__tcfapilocator" }
            || facts.scriptHosts.contains { host in consentHosts.contains { within(host, $0) } }
        let covering = facts.cover.contains { $0.coverage >= 0.5 && $0.markers.contains(where: consent) }
        if covering || (present && facts.scrollLocked) { return .cookieWall }
        return shown ? .cookies : nil
    }

    // MARK: Trackers

    /// Third-party sites whose loads failed. With Field's blocker on, a
    /// blocked script, picture or frame fails like any other, so that's what
    /// it stopped (and, offline, anything else, but then there's no page).
    static func trackers(_ facts: PageFacts, site: (String) -> String) -> Int {
        guard let own = facts.final?.host() ?? facts.requested?.host() else { return 0 }
        let home = site(own.lowercased())
        return Set(facts.failedHosts.map { site($0.lowercased()) }).subtracting([home, ""]).count
    }

    // MARK: Matching

    /// A host that is `domain` or under it.
    static func within(_ host: String, _ domain: String) -> Bool {
        let host = host.lowercased()
        return host == domain || host.hasSuffix("." + domain)
    }

    /// An id or class name's words: `c-paywall__inner` is c, paywall, inner.
    static func tokens(_ marker: String) -> [String] {
        marker.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// Whether the marker's words hold `words` in a row:
    /// `sp_message_container_12` has sp, message, container.
    static func has(_ marker: String, _ words: [String]) -> Bool {
        let parts = tokens(marker)
        guard parts.count >= words.count else { return false }
        return (0...(parts.count - words.count)).contains { start in
            words.indices.allSatisfy { parts[start + $0] == words[$0] }
        }
    }
}
