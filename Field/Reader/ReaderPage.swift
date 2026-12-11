// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import UIKit

/// The reading page: an article in a document of Field's own, set for
/// reading. Its policy lets nothing run and nothing load but pictures, and
/// the web view that shows it has page scripts off too (ReaderView).
enum ReaderPage {
    /// What the page may do: show its pictures, and its own styles. No
    /// scripts, frames, fonts, media, forms or anything else from the network.
    static let policy = "default-src 'none'; img-src http: https: data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"

    /// The whole document for `article`, set as `style` says. `scale` is the
    /// phone's text size against the default, so Reader grows with Dynamic Type.
    static func html(for article: ReaderArticle, style: ReaderStyle, scale: Double = 1) -> String {
        let header = [
            article.site.map { "<p class=\"site\">\(escape($0))</p>" },
            "<h1 class=\"title\">\(escape(article.title))</h1>",
            "<p class=\"meta\">\(escape(article.meta))</p>",
        ].compactMap { $0 }.joined()
        let lang = article.lang.map { " lang=\"\(escape($0))\"" } ?? ""
        let dir = article.dir.map { " dir=\"\($0)\"" } ?? ""
        return """
        <!doctype html>
        <html\(lang)\(dir) \(attributes(style, scale: scale))>
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(policy)">
        <meta name="referrer" content="no-referrer">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>\(escape(article.title))</title>
        <style>\(css)</style>
        </head>
        <body><main><header>\(header)</header><article>\(article.html)</article></main></body>
        </html>
        """
    }

    /// The `<html>` element's attributes that carry the style, which
    /// ReaderView changes in place without loading the page again.
    static func attributes(_ style: ReaderStyle, scale: Double) -> String {
        "data-face=\"\(style.face.rawValue)\" data-theme=\"\(style.theme.rawValue)\" style=\"\(variables(style, scale: scale))\""
    }

    static func variables(_ style: ReaderStyle, scale: Double) -> String {
        let size = (style.size * scale * 10).rounded() / 10
        // Leading follows the size drawn, Dynamic Type included: big text needs less.
        let leading = ReaderStyle.lineHeight(size: size, face: style.face)
        return "--size: \(size)px; --leading: \(leading);"
    }

    static func escape(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
            .replacing("\"", with: "&quot;").replacing("'", with: "&#39;")
    }

    /// Every theme's colours, chosen by `data-theme`, then the type. Auto
    /// carries both of Palette's looks and lets the web view's own look choose.
    static let css: String = {
        let themes = ReaderStyle.Theme.allCases.map { theme -> String in
            let colours = ReaderColours.of(theme)
            let selector = "html[data-theme=\"\(theme.rawValue)\"]"
            switch colours.style {
            case .unspecified:
                return """
                \(selector) { color-scheme: light dark; \(colours.css(in: .light)) }
                @media (prefers-color-scheme: dark) { \(selector) { \(colours.css(in: .dark)) } }
                """
            case .dark:
                return "\(selector) { color-scheme: dark; \(colours.css(in: .dark)) } \(selector) img { filter: brightness(0.86); }"
            default:
                return "\(selector) { color-scheme: light; \(colours.css(in: .light)) }"
            }
        }
        return themes.joined(separator: "\n") + "\n" + type
    }()

    /// The measure stays near 66 characters on wide screens, the margins
    /// keep to the sheet's on narrow ones, and everything is in em so a size
    /// step moves the whole page together.
    private static let type = """
    :root { --serif: ui-serif, "New York", Georgia, serif; --sans: -apple-system, system-ui, sans-serif;
      --mono: ui-monospace, "SF Mono", Menlo, monospace; --face: var(--serif); --gutter: max(22px, env(safe-area-inset-left)); }
    html[data-face="sans"] { --face: var(--sans); }
    html { -webkit-text-size-adjust: 100%; background: var(--ground); }
    body { margin: 0; background: var(--ground); color: var(--ink); font-family: var(--face); font-size: var(--size);
      line-height: var(--leading); font-kerning: normal; font-variant-ligatures: common-ligatures;
      -webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility; overflow-wrap: break-word;
      hanging-punctuation: first allow-end last; -webkit-tap-highlight-color: transparent; }
    main { max-width: 34em; margin: 0 auto; padding: 30px var(--gutter) 140px; }
    header { margin: 0 0 2em; }
    .site { font: 500 0.7em/1.3 var(--sans); color: var(--muted); margin: 0 0 1.1em; }
    .title { font-family: var(--face); font-size: min(1.6em, 40px); line-height: 1.16; font-weight: 700; letter-spacing: -0.012em;
      margin: 0; text-wrap: balance; }
    html[data-face="serif"] .title { font-weight: 600; letter-spacing: -0.005em; }
    .meta { font: 400 0.72em/1.45 var(--sans); color: var(--muted); margin: 1em 0 0; }
    article > :first-child { margin-top: 0; }
    p { margin: 0 0 1em; text-wrap: pretty; hyphens: auto; -webkit-hyphens: auto; }
    h1, h2, h3, h4, h5, h6 { font-family: var(--face); line-height: 1.25; text-wrap: balance; margin: 1.8em 0 0.55em; }
    h1, h2 { font-size: 1.24em; font-weight: 650; letter-spacing: -0.006em; }
    h3 { font-size: 1.08em; font-weight: 650; }
    h4, h5, h6 { font-size: 1em; font-weight: 650; }
    a { color: inherit; text-decoration: underline; text-decoration-color: var(--faint);
      text-decoration-thickness: 1px; text-underline-offset: 0.2em; border-radius: 3px; }
    a:active { background: var(--wash); }
    strong, b { font-weight: 650; }
    img, svg, picture, video { max-width: 100%; height: auto; }
    img { display: block; margin: 1.6em auto; border-radius: 8px; background: var(--wash); }
    img.glyph { display: inline; margin: 0; vertical-align: -0.15em; max-height: 1.2em; width: auto; border-radius: 0; background: none; }
    p > img:only-child, a > img { margin: 1.6em auto; }
    figure { margin: 1.8em 0; }
    figure img { margin: 0 auto; }
    figure > p { margin: 0; }
    figcaption, .caption { font: 400 0.76em/1.45 var(--sans); color: var(--muted); margin: 0.7em 0 0; text-wrap: pretty; }
    figcaption p { margin: 0 0 0.4em; }
    blockquote { margin: 1.5em 0; padding: 0 0 0 1em; border-left: 2px solid var(--faint); color: var(--soft); }
    blockquote p:last-child { margin-bottom: 0; }
    ul, ol { margin: 0 0 1em; padding-left: 1.35em; }
    li { margin: 0.35em 0; padding-left: 0.1em; }
    li::marker { color: var(--muted); }
    li > p { margin: 0 0 0.5em; }
    dl { margin: 0 0 1em; } dt { font-weight: 650; } dd { margin: 0 0 0.6em 1.2em; }
    hr { border: 0; height: 1px; background: var(--hairline); margin: 2.2em 0; }
    code, kbd, samp { font-family: var(--mono); font-size: 0.84em; background: var(--wash); padding: 0.12em 0.32em; border-radius: 5px; }
    pre { font: 0.76em/1.55 var(--mono); background: var(--wash); padding: 1em 1.1em; border-radius: 11px; margin: 1.5em 0;
      overflow-x: auto; white-space: pre; tab-size: 4; -webkit-overflow-scrolling: touch; }
    pre code { background: none; padding: 0; font-size: inherit; border-radius: 0; }
    .table { overflow-x: auto; margin: 1.6em 0; -webkit-overflow-scrolling: touch; }
    table { border-collapse: collapse; font: 0.76em/1.45 var(--sans); min-width: 100%; font-variant-numeric: tabular-nums; }
    th, td { border-bottom: 1px solid var(--hairline); padding: 0.55em 0.9em 0.55em 0; text-align: left; vertical-align: top; }
    th { font-weight: 600; color: var(--ink); border-bottom-color: var(--faint); }
    caption { caption-side: bottom; color: var(--muted); padding-top: 0.6em; text-align: left; }
    sup, sub { font-size: 0.7em; line-height: 0; }
    sup a, a[href^="#"] { text-decoration: none; }
    sup a { padding: 0 0.15em; color: var(--muted); }
    :target { background: var(--wash); border-radius: 4px; box-shadow: 0 0 0 0.25em var(--wash); }
    .embed a { display: block; font: 500 0.8em/1.4 var(--sans); color: var(--muted); text-decoration: none;
      border: 1px solid var(--hairline); border-radius: 11px; padding: 0.9em 1em; }
    small { font-size: 0.82em; }
    abbr[title] { text-decoration: none; }
    mark { background: var(--wash); color: inherit; }
    ::selection { background: color-mix(in srgb, var(--ink) 14%, transparent); }
    """
}
