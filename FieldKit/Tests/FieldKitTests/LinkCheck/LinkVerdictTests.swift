import Foundation
import Testing
@testable import FieldKit

/// Checking a link before you open it: what a cookieless visit to the page
/// found, read as one short verdict. Each fixture is the JSON the app's page
/// script gives, as it gives it, plus what the response said.
struct LinkVerdictTests {
    /// The page script's output for `url`, over a clean article by default.
    func facts(_ json: String = "{}", url: String = "https://news.example.com/2026/story",
               status: Int? = 200, headers: [String: String] = [:]) throws -> PageFacts {
        var facts = try JSONDecoder().decode(PageFacts.self, from: Data(json.utf8))
        facts.requested = URL(string: url)!
        if facts.final == nil { facts.final = facts.requested }
        facts.status = status
        facts.headers = headers
        return facts
    }

    func verdict(_ facts: PageFacts) -> LinkVerdict {
        LinkVerdict(facts)
    }

    // MARK: Clear

    @Test func aPlainPageLooksClear() throws {
        let page = try facts(#"{"title": "A story", "words": 900, "bytes": 800000, "requests": 30}"#)
        #expect(verdict(page).findings == [.clear])
        #expect(verdict(page).text == "Looks clear")
    }

    @Test func missingKeysReadAsNothingFound() throws {
        let page = try facts()
        #expect(page.words == 0 && page.markers.isEmpty && page.bytes == 0)
        #expect(verdict(page).findings == [.clear])
    }

    // MARK: Paywalls

    @Test func jsonLDThatIsntFreeIsAPaywall() throws {
        let page = try facts(#"""
        {"words": 120, "jsonLD": ["{\"@context\":\"https://schema.org\",\"@type\":\"NewsArticle\",\"isAccessibleForFree\":false,\"hasPart\":{\"@type\":\"WebPageElement\",\"isAccessibleForFree\":false,\"cssSelector\":\".paywalled\"}}"]}
        """#)
        #expect(verdict(page).findings == [.paywall])
        #expect(verdict(page).text == "Paywall")
    }

    /// Spelled as a string, inside a graph, in any case.
    @Test func jsonLDPaywallInAGraphAsAString() throws {
        let page = try facts(#"""
        {"jsonLD": ["{\"@graph\":[{\"@type\":\"WebSite\"},{\"@type\":\"Article\",\"isAccessibleForFree\":\"False\"}]}"]}
        """#)
        #expect(verdict(page).findings.contains(.paywall))
    }

    @Test func freeJSONLDIsNoPaywall() throws {
        let page = try facts(#"{"words": 900, "jsonLD": ["{\"@type\":\"Article\",\"isAccessibleForFree\":true}", "not json"]}"#)
        #expect(verdict(page).findings == [.clear])
    }

    /// Metered: a first, cookieless visit is usually let through.
    @Test func meteredContentTierSaysSo() throws {
        let page = try facts(#"{"words": 900, "contentTier": "metered", "jsonLD": ["{\"isAccessibleForFree\":false}"]}"#)
        #expect(verdict(page).findings == [.metered])
        #expect(verdict(page).text == "Metered paywall")
    }

    @Test func lockedContentTierIsAPaywall() throws {
        let page = try facts(#"{"words": 200, "contentTier": "locked"}"#)
        #expect(verdict(page).findings == [.paywall])
    }

    /// A paywall vendor's script alone proves nothing (Piano also does
    /// analytics); its box on screen does.
    @Test func aVisiblePaywallBoxIsAPaywall() throws {
        let vendorOnly = try facts(#"{"words": 900, "scriptHosts": ["cdn.tinypass.com"]}"#)
        #expect(verdict(vendorOnly).findings == [.clear])
        let shown = try facts(#"{"words": 300, "scriptHosts": ["cdn.tinypass.com"], "markers": ["tp-modal", "article-body"]}"#)
        #expect(verdict(shown).findings == [.paywall])
        let poool = try facts(#"{"words": 300, "markers": ["poool-widget"]}"#)
        #expect(verdict(poool).findings == [.paywall])
        let plain = try facts(#"{"words": 300, "markers": ["c-paywall__inner"]}"#)
        #expect(verdict(plain).findings == [.paywall])
    }

    /// "paywall" inside a longer word isn't one: a no-paywall badge.
    @Test func paywallMarkersMatchWholeWords() throws {
        let page = try facts(#"{"words": 900, "markers": ["nopaywallbadge"]}"#)
        #expect(verdict(page).findings == [.clear])
    }

    // MARK: Sign-in walls

    @Test func aRedirectToSignInAsksYouToSignIn() throws {
        let page = try facts(#"{"final": "https://www.instagram.com/accounts/login/?next=%2Fp%2Fabc%2F", "words": 60, "passwordFields": 1}"#,
                             url: "https://www.instagram.com/p/abc/")
        #expect(verdict(page).findings == [.signIn])
        #expect(verdict(page).text == "Asks you to sign in")
    }

    @Test func linkedInsAuthwall() throws {
        let page = try facts(#"{"final": "https://www.linkedin.com/authwall?trk=bf", "words": 400}"#,
                             url: "https://www.linkedin.com/posts/someone_activity-1")
        #expect(verdict(page).findings == [.signIn])
    }

    /// A sign-in host of its own, like Google's or Microsoft's.
    @Test func aRedirectToAnAccountsHost() throws {
        let page = try facts(#"{"final": "https://accounts.google.com/v3/signin/identifier?continue=x", "words": 80, "passwordFields": 0}"#,
                             url: "https://docs.google.com/document/d/1/edit")
        #expect(verdict(page).findings == [.signIn])
    }

    /// A page that is mostly a password form, without a redirect.
    @Test func aPageThatIsAPasswordForm() throws {
        let page = try facts(#"{"words": 40, "passwordFields": 1}"#, url: "https://app.example.com/dashboard")
        #expect(verdict(page).findings == [.signIn])
        let article = try facts(#"{"words": 1500, "passwordFields": 1}"#)
        #expect(verdict(article).findings == [.clear])
    }

    @Test func unauthorisedAsksYouToSignIn() throws {
        let page = try facts(#"{"words": 10}"#, status: 401)
        #expect(verdict(page).findings == [.signIn])
    }

    /// "auth" in a word is not a sign-in path: an author page.
    @Test func anAuthorPageIsNoSignIn() throws {
        let page = try facts(#"{"words": 600}"#, url: "https://example.com/authors/jane")
        #expect(verdict(page).findings == [.clear])
    }

    // MARK: Cookie walls

    @Test func aConsentPlatformCoveringThePageIsACookieWall() throws {
        let page = try facts(#"""
        {"words": 700, "scriptHosts": ["cdn.cookielaw.org"], "markers": ["onetrust-banner-sdk", "onetrust-pc-dark-filter"],
         "cover": [{"markers": ["onetrust-pc-dark-filter"], "coverage": 1.0}]}
        """#)
        #expect(verdict(page).findings == [.cookieWall])
        #expect(verdict(page).text == "Cookie wall")
    }

    /// Sourcepoint's message lives in a frame inside a fixed container.
    @Test func sourcepointCoveringThePage() throws {
        let page = try facts(#"""
        {"words": 50, "scriptHosts": ["cdn.privacy-mgmt.com"], "markers": ["sp_message_container_123"],
         "cover": [{"markers": ["sp_message_container_123"], "coverage": 0.98}], "scrollLocked": true}
        """#)
        #expect(verdict(page).findings == [.cookieWall])
    }

    /// The TCF stub's locator frame plus a locked scroll, whoever's CMP it is.
    @Test func tcfWithScrollLockedIsAWall() throws {
        let page = try facts(#"{"words": 600, "frames": ["__tcfapiLocator"], "scrollLocked": true}"#)
        #expect(verdict(page).findings == [.cookieWall])
    }

    /// A banner along the bottom you can scroll past.
    @Test func aConsentBannerJustAsks() throws {
        let page = try facts(#"{"words": 800, "scriptHosts": ["sdk.privacy-center.org"], "markers": ["didomi-host", "didomi-notice"]}"#)
        #expect(verdict(page).findings == [.cookies])
        #expect(verdict(page).text == "Asks about cookies")
    }

    /// A CMP's script with nothing on screen: nothing to say.
    @Test func aConsentScriptAloneSaysNothing() throws {
        let page = try facts(#"{"words": 800, "scriptHosts": ["consent.cookiebot.com"]}"#)
        #expect(verdict(page).findings == [.clear])
    }

    /// A big overlay that isn't about consent (a newsletter) isn't a cookie wall.
    @Test func aNewsletterOverlayIsntACookieWall() throws {
        let page = try facts(#"{"words": 800, "cover": [{"markers": ["newsletter-modal"], "coverage": 0.9}], "scrollLocked": true}"#)
        #expect(verdict(page).findings == [.clear])
    }

    /// An overlay that names consent is one, whoever made it.
    @Test func aHomemadeConsentOverlay() throws {
        let page = try facts(#"{"words": 800, "cover": [{"markers": ["gdpr-consent-overlay"], "coverage": 0.9}]}"#)
        #expect(verdict(page).findings == [.cookieWall])
    }

    // MARK: Weight and trackers

    @Test func aHeavyPageSaysHowHeavy() throws {
        let page = try facts(#"{"words": 900, "bytes": 8200000, "requests": 180}"#)
        #expect(verdict(page).findings == [.heavy(bytes: 8_200_000)])
        #expect(verdict(page).text == "Heavy: 8.2 MB")
        let lighter = try facts(#"{"words": 900, "bytes": 4900000}"#)
        #expect(verdict(lighter).findings == [.clear])
        let huge = try facts(#"{"bytes": 23400000}"#)
        #expect(verdict(huge).text == "Heavy: 23 MB")
    }

    /// Third-party loads that failed, by site, with the page's own left out.
    @Test func trackersCountBlockedThirdPartySites() throws {
        let page = try facts(#"""
        {"words": 900,
         "scriptHosts": ["www.googletagmanager.com", "static.news.example.com", "cdn.jsdelivr.net", "connect.facebook.net"],
         "failedHosts": ["www.googletagmanager.com", "connect.facebook.net", "www.google-analytics.com",
                         "stats.g.doubleclick.net", "ad.doubleclick.net", "img.news.example.com"]}
        """#)
        #expect(verdict(page).findings == [.clear, .trackers(4)])
        #expect(verdict(page).text == "Looks clear · 4 trackers blocked")
    }

    @Test func oneTracker() throws {
        let page = try facts(#"{"words": 900, "failedHosts": ["www.google-analytics.com"]}"#)
        #expect(verdict(page).text == "Looks clear · 1 tracker blocked")
    }

    /// A wall first, then the weight; at most two things said.
    @Test func atMostTwoFindingsWallFirst() throws {
        let page = try facts(#"""
        {"words": 100, "contentTier": "locked", "bytes": 9000000, "failedHosts": ["www.google-analytics.com"],
         "scriptHosts": ["cdn.cookielaw.org"], "markers": ["onetrust-banner-sdk"]}
        """#)
        #expect(verdict(page).findings == [.paywall, .cookies, .heavy(bytes: 9_000_000), .trackers(1)])
        #expect(verdict(page).text == "Paywall · Asks about cookies")
    }

    @Test func heavyWithTrackers() throws {
        let page = try facts(#"{"words": 900, "bytes": 6000000, "failedHosts": ["a.tracker.net", "b.other.io"]}"#)
        #expect(verdict(page).text == "Heavy: 6 MB · 2 trackers blocked")
    }

    // MARK: Couldn't check

    /// A bot check is the check failing, not a wall on the page.
    @Test func cloudflaresChallengeCouldntBeChecked() throws {
        let header = try facts(#"{"title": "Just a moment...", "words": 20}"#, status: 403, headers: ["cf-mitigated": "challenge"])
        #expect(verdict(header).findings == [.unchecked])
        #expect(verdict(header).text == "Couldn't check")
        let title = try facts(#"{"title": "Just a moment...", "words": 20}"#, status: 503)
        #expect(verdict(title).findings == [.unchecked])
        let turnstile = try facts(#"{"words": 30, "scriptHosts": ["challenges.cloudflare.com"], "passwordFields": 0}"#)
        #expect(verdict(turnstile).findings == [.unchecked])
    }

    @Test func otherBotChecks() throws {
        let datadome = try facts(#"{"words": 10, "frames": [], "scriptHosts": ["ct.captcha-delivery.com"]}"#, status: 403)
        #expect(verdict(datadome).findings == [.unchecked])
        let perimeterX = try facts(#"{"words": 25, "markers": ["px-captcha"]}"#)
        #expect(verdict(perimeterX).findings == [.unchecked])
        let limited = try facts(#"{"words": 25}"#, status: 429)
        #expect(verdict(limited).findings == [.unchecked])
    }

    /// Turnstile on a long page is a form on it, not a gate before it.
    @Test func turnstileInALongPageIsFine() throws {
        let page = try facts(#"{"words": 1200, "scriptHosts": ["challenges.cloudflare.com"]}"#)
        #expect(verdict(page).findings == [.clear])
    }

    @Test func serverErrorsAndForbiddenCouldntBeChecked() throws {
        #expect(verdict(try facts(#"{"words": 5}"#, status: 500)).findings == [.unchecked])
        #expect(verdict(try facts(#"{"words": 5}"#, status: 403)).findings == [.unchecked])
    }

    @Test func aMissingPageSaysSo() throws {
        let page = try facts(#"{"title": "Not found", "words": 30}"#, status: 404)
        #expect(verdict(page).findings == [.missing])
        #expect(verdict(page).text == "Page not found")
    }

    @Test func aFailedCheckReadsAsCouldntCheck() {
        #expect(LinkVerdict.couldntCheck.findings == [.unchecked])
        #expect(LinkVerdict.couldntCheck.text == "Couldn't check")
    }

    // MARK: Look

    /// Walls and failures are cautions; clear is good; weight and trackers are just facts.
    @Test func eachVerdictHasATone() throws {
        #expect(verdict(try facts(#"{"contentTier": "locked"}"#)).tone == .caution)
        #expect(verdict(try facts(#"{"words": 900}"#)).tone == .clear)
        #expect(verdict(try facts(#"{"bytes": 9000000}"#)).tone == .note)
        #expect(LinkVerdict.couldntCheck.tone == .quiet)
    }
}
