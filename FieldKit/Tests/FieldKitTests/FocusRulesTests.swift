// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
import Testing
@testable import FieldKit

/// Focus's cheap rules: what a page's address and title say about it
/// before any model is asked, and what stands when there's no model.
struct FocusRulesTests {
    let goal = "finish the chem lab report"
    let google = Engine.google.template(custom: "")

    func call(_ url: String, _ title: String = "", goal: String? = nil, known: Set<String> = []) -> FocusRules.Call {
        FocusRules.judge(.init(url: URL(string: url)!, title: title), goal: goal ?? self.goal, engine: google,
                         known: known, site: { GuardRules.bundled.site(of: $0) })
    }

    @Test func theGoalsWordsLeaveOutTheTaskItself() {
        #expect(FocusRules.words(of: "Finish the chem lab report!") == ["chem", "lab"])
        #expect(FocusRules.words(of: "study for Tuesday's biology quiz") == ["biology"])
        #expect(FocusRules.words(of: "  ") == [])
        // Accents and case aside.
        #expect(FocusRules.words(of: "Révolution française essay") == ["revolution", "francaise"])
    }

    @Test func aSearchIsAlwaysOnTopic() {
        #expect(call("https://www.google.com/search?q=funny+cats", "funny cats - Google Search") == .on)
        // Another engine's results too, whichever is chosen in Settings.
        #expect(call("https://duckduckgo.com/?q=titration+curve", "titration curve at DuckDuckGo") == .on)
        #expect(call("https://www.youtube.com/results?search_query=cats", "cats - YouTube") != .on)
    }

    @Test func aPageSayingTheGoalsWordsIsOnTopic() {
        #expect(call("https://example.com/a", "Lab report format | General Chemistry") == .on)
        // "chem" is the start of "chemistry"; "labs" is "lab".
        #expect(call("https://example.com/a", "Chemistry for beginners") == .on)
        #expect(call("https://example.com/a", "Safety in school labs") == .on)
        // In the address, when the title says nothing.
        #expect(call("https://example.com/courses/chem-101/syllabus", "Syllabus") == .on)
    }

    /// "report" is what's being done, not what it's about.
    @Test func theTasksOwnWordsMatchNothing() {
        #expect(call("https://example.com/a", "Tonight's weather report") == .unsure(lean: .on))
        #expect(call("https://www.youtube.com/watch?v=1", "Weather report, live", goal: "finish the report")
            == .unsure(lean: .off))
    }

    @Test func aSiteTheGoalNamesIsOnTopic() {
        #expect(call("https://www.reddit.com/message/inbox", "Inbox", goal: "answer my reddit messages") == .on)
        #expect(call("https://www.youtube.com/", "YouTube", goal: "upload the youtube video") == .on)
        #expect(call("https://github.com/pulls", "Pull requests", goal: "review github PRs") == .on)
    }

    @Test func referenceAndDocsLeanOnTopic() {
        for address in [
            "https://en.wikipedia.org/wiki/Capybara",
            "https://developer.mozilla.org/en-US/docs/Web/CSS/gap",
            "https://docs.python.org/3/library/itertools.html",
            "https://ocw.mit.edu/courses/5-111sc/",
            "https://stackoverflow.com/questions/1/how",
            "https://docs.google.com/document/d/1/edit",
            "https://www.khanacademy.org/science",
        ] {
            #expect(call(address, "Something else entirely") == .on, "\(address)")
        }
    }

    @Test func anObviousFeedIsOffTopic() {
        for address in [
            "https://www.youtube.com/",
            "https://m.youtube.com/shorts/abc",
            "https://www.reddit.com/",
            "https://www.reddit.com/r/all/",
            "https://x.com/home",
            "https://www.instagram.com/reels/xyz/",
            "https://www.tiktok.com/foryou",
            "https://www.facebook.com/",
            "https://www.twitch.tv/",
            "https://www.netflix.com/browse",
        ] {
            #expect(call(address, "Home") == .off, "\(address)")
        }
    }

    /// A page inside one may be the lecture: a model's to say, and off
    /// when there's none.
    @Test func aPageOnAFeedSiteLeansOff() {
        #expect(call("https://www.youtube.com/watch?v=1", "Top 10 goals of the season") == .unsure(lean: .off))
        #expect(call("https://www.reddit.com/r/aww/comments/1/x/", "A very small dog") == .unsure(lean: .off))
        // Saying the goal's words, it leans the other way.
        #expect(call("https://www.youtube.com/watch?v=2", "Titration lab walkthrough") == .unsure(lean: .on))
    }

    @Test func aSiteAlreadyOnTopicStaysSo() {
        #expect(call("https://pubs.example.com/b", "Volume 12", known: ["example.com"]) == .on)
        // Never a feed, whatever was on it before.
        #expect(call("https://www.youtube.com/watch?v=1", "Top 10", known: ["youtube.com"]) == .unsure(lean: .off))
    }

    @Test func anythingElseLeansOnTopic() {
        #expect(call("https://example.com/a", "A page about nothing much") == .unsure(lean: .on))
        #expect(call("https://www.nytimes.com/", "The New York Times") == .unsure(lean: .on))
    }

    @Test func feedsAreKnownBySite() {
        #expect(FocusRules.isFeed("youtube.com"))
        #expect(!FocusRules.isFeed("wikipedia.org"))
        #expect(FocusRules.isFeed("tour.test", also: ["tour.test"]))
    }

    /// What the model is asked: the goal and the page, never more than a
    /// short excerpt of it.
    @Test func theQuestionCarriesAShortExcerpt() {
        let long = String(repeating: "word  \n ", count: 400)
        let question = FocusRules.question(goal: goal, page: .init(url: URL(string: "https://www.example.com/a?token=secret")!,
                                                                   title: "A title"), excerpt: long)
        #expect(question.contains("Goal: finish the chem lab report"))
        #expect(question.contains("Site: example.com"))
        #expect(question.contains("Title: A title"))
        // The address's query never goes in, and the text is cut and its space squeezed.
        #expect(!question.contains("secret"))
        #expect(!question.contains("  "))
        #expect(question.count < 900)
    }
}
