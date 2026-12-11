// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import Foundation
import FoundationModels

/// The one seam between Focus and a language model: Apple's on-device
/// model in the app, a scripted one in the tests. What's asked, and
/// whether to ask at all, is FocusJudge's and FieldKit's.
nonisolated protocol FocusLanguageModel: Sendable {
    /// Whether the page in `question` is on topic for its goal. Throws
    /// when the model won't say (a guardrail, a language it doesn't do).
    func onTopic(_ question: String, instructions: String) async throws -> Bool
}

/// The model's answer, by guided generation: one yes or no.
@Generable
nonisolated struct FocusAnswer {
    @Guide(description: "True when the page is on topic for the goal, false when it's a distraction from it")
    var onTopic: Bool
}

/// Apple's on-device model. A fresh session for each page, so one page's
/// text never reaches the next one's answer, and greedy sampling: the same
/// page gets the same answer.
nonisolated struct SystemFocusModel: FocusLanguageModel {
    /// Nil when there's no model on this phone, it's off, still
    /// downloading, or doesn't do the phone's language: then the rules decide.
    static func ifAvailable() -> SystemFocusModel? {
        let model = SystemLanguageModel.default
        guard case .available = model.availability, model.supportsLocale() else { return nil }
        return SystemFocusModel()
    }

    func onTopic(_ question: String, instructions: String) async throws -> Bool {
        let session = LanguageModelSession(model: .default, instructions: instructions)
        let options = GenerationOptions(samplingMode: .greedy)
        return try await session.respond(to: question, generating: FocusAnswer.self, options: options).content.onTopic
    }
}

/// Says whether a page is on topic for a session's goal, on the phone and
/// nowhere else. FieldKit's rules first, from the address and the title;
/// only what they can't say goes to the model, with a short piece of the
/// page's text. With no model, or in Low Power Mode, the rules' own lean
/// stands. Its own actor, so none of it runs on the main thread.
actor FocusJudge {
    nonisolated struct Ruling: Sendable, Equatable {
        var verdict: FocusRules.Verdict
        /// The model said so, rather than the rules.
        var byModel = false
    }

    private let model: @Sendable () -> (any FocusLanguageModel)?
    private let lowPower: @Sendable () -> Bool
    private let site: @Sendable (String) -> String
    /// Sites taken as feeds besides FieldKit's own: the tours' stand-ins.
    let feeds: Set<String>

    /// The model is asked for each time, since it can finish downloading,
    /// or be switched on, while the app runs.
    init(model: @escaping @Sendable () -> (any FocusLanguageModel)? = FocusJudge.systemModel,
         lowPower: @escaping @Sendable () -> Bool = { Power.lowPowerMode() },
         feeds: Set<String> = FocusJudge.launchFeeds,
         site: @escaping @Sendable (String) -> String = { GuardRules.bundled.site(of: $0) }) {
        self.model = model
        self.lowPower = lowPower
        self.feeds = feeds
        self.site = site
    }

    static let systemModel: @Sendable () -> (any FocusLanguageModel)? = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-FieldFocusRules") { return nil }
        #endif
        return SystemFocusModel.ifAvailable()
    }

    /// `-FieldFocusFeeds a.test,b.test`: sites the tours treat as feeds,
    /// taken from the launch arguments only, as the other seeds are.
    nonisolated static var launchFeeds: Set<String> {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        guard let list = arguments["FieldFocusFeeds"] as? String else { return [] }
        return Set(list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
    }

    /// `excerpt` reads the start of the page's text, and is only called
    /// when the model is going to be asked.
    func rule(on page: FocusRules.Page, goal: String, engine: String, known: Set<String>,
              excerpt: @MainActor @Sendable () async -> String) async -> Ruling {
        switch FocusRules.judge(page, goal: goal, engine: engine, known: known, feeds: feeds, site: site) {
        case .on:
            return Ruling(verdict: .on)
        case .off:
            return Ruling(verdict: .off)
        case .unsure(let lean):
            // Low Power Mode: the rules only, no model calls.
            guard !lowPower(), let model = model() else { return Ruling(verdict: lean) }
            let question = FocusRules.question(goal: goal, page: page, excerpt: await excerpt())
            guard let on = try? await model.onTopic(question, instructions: FocusRules.instructions) else {
                return Ruling(verdict: lean)
            }
            return Ruling(verdict: on ? .on : .off, byModel: true)
        }
    }
}
