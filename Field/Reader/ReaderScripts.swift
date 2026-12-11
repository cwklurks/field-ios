// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// The scripts Reader runs in a tab, all in Field's own world (Tab.world), so
/// the page sees none of them. Mozilla's Readability (Field/Resources/
/// Readability, Apache License 2.0, see NOTICE.md) does the reading; what's
/// here asks it, and cleans what it gives back.
enum ReaderScripts {
    /// The version vendored in Field/Resources/Readability. Change it with the files.
    static let readabilityVersion = "0.6.0"

    /// Readability's own files, read from the app once each.
    nonisolated static let readability = bundled("Readability")
    nonisolated static let readerable = bundled("Readability-readerable")

    private nonisolated static func bundled(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("\(name).js is missing from the app")
        }
        return source
    }

    /// Whether the page looks like an article. Only reads: it runs on the
    /// page's own document, which it never changes, rather than paying for a
    /// copy of it on every load.
    static var check: String {
        readerable + """

        return isProbablyReaderable(document);
        """
    }

    /// The article, cleaned, or null. Readability rearranges the document it
    /// reads, so it gets a copy: the page itself is never touched. A copy is
    /// never shown, so nothing in it loads or runs.
    static var extract: String {
        readability + "\n" + clean + """

        const copy = document.cloneNode(true);
        const article = new Readability(copy, { serializer: (el) => el }).parse();
        if (!article || !article.content) return null;
        const root = article.content;
        fieldClean(root, article.title || "", location.href);
        if (!root.textContent.trim()) return null;
        return {
            title: article.title || "",
            heading: (document.querySelector("article h1, main h1, h1") || {}).textContent || "",
            byline: article.byline || "",
            siteName: article.siteName || "",
            publishedTime: article.publishedTime || "",
            excerpt: article.excerpt || "",
            lang: article.lang || document.documentElement.lang || "",
            dir: article.dir || "",
            html: root.innerHTML,
            text: root.textContent,
        };
        """
    }

    /// What Readability leaves can still carry scripts, handlers and frames.
    /// Everything that could run or fetch goes; elements keep only the
    /// attributes on a short list; links keep only web, mail and phone
    /// addresses. A video becomes a plain link to it. Reader's page also
    /// forbids scripts outright (ReaderPage's policy), so this is the first
    /// of two walls, not the only one.
    static let clean = #"""
    function fieldClean(root, title, page) {
        const doc = root.ownerDocument;
        const pageBase = page.split("#")[0];
        const web = (value) => {
            try {
                const url = new URL(value, page);
                return url.protocol === "http:" || url.protocol === "https:" ? url : null;
            } catch (e) { return null; }
        };

        // A video in a frame: a link to it instead.
        for (const frame of root.querySelectorAll("iframe, embed, object, video")) {
            const url = web(frame.getAttribute("src") || frame.getAttribute("data-src") || frame.getAttribute("data") || "");
            if (!url) { frame.remove(); continue; }
            const p = doc.createElement("p");
            p.setAttribute("class", "embed");
            const a = doc.createElement("a");
            a.setAttribute("href", url.href);
            a.textContent = "Video on " + url.hostname.replace(/^www\./, "");
            p.appendChild(a);
            frame.replaceWith(p);
        }

        root.querySelectorAll([
            "script", "noscript", "style", "link", "meta", "base", "title", "iframe", "frame", "frameset",
            "object", "embed", "applet", "form", "input", "button", "select", "textarea", "dialog",
            "template", "slot", "audio", "video", "track", "canvas", "portal", "math annotation-xml",
            "svg foreignObject", "svg script", "svg animate", "svg set", "svg animateMotion", "svg animateTransform",
        ].join(",")).forEach((el) => el.remove());

        const everywhere = new Set(["id", "title", "lang", "dir"]);
        const allowed = {
            a: ["href"], img: ["src", "srcset", "sizes", "alt", "width", "height"],
            source: ["srcset", "sizes", "media", "type"], td: ["colspan", "rowspan", "headers"],
            th: ["colspan", "rowspan", "headers", "scope"], ol: ["start", "reversed", "type"], li: ["value"],
            time: ["datetime"], blockquote: ["cite"], q: ["cite"], col: ["span"], colgroup: ["span"],
        };
        const ours = new Set(["embed", "table", "glyph"]);
        const svgLink = /^(href|xlink:href)$/i;

        for (const el of [root, ...root.querySelectorAll("*")]) {
            const tag = el.localName;
            const inSVG = el.namespaceURI === "http://www.w3.org/2000/svg";
            for (const attr of [...el.attributes]) {
                const name = attr.name.toLowerCase();
                let keep;
                if (name.startsWith("on")) keep = false;
                else if (inSVG) keep = !svgLink.test(name) || attr.value.trim().startsWith("#");
                else if (name === "class") keep = ours.has(attr.value);
                else keep = everywhere.has(name) || (allowed[tag] || []).includes(name);
                if (!keep) el.removeAttribute(attr.name);
            }
            if (tag === "a" && el.hasAttribute("href")) {
                const href = el.getAttribute("href").trim();
                let url = null;
                try { url = new URL(href, page); } catch (e) {}
                if (href.startsWith("#")) {
                    // A footnote on this page.
                } else if (url && url.hash && url.href.split("#")[0] === pageBase) {
                    el.setAttribute("href", url.hash);
                } else if (url && /^(https?|mailto|tel):$/.test(url.protocol)) {
                    el.setAttribute("href", url.href);
                } else {
                    el.removeAttribute("href");
                }
            }
            if (tag === "img") {
                const src = el.getAttribute("src") || "";
                const url = web(src);
                if (url) el.setAttribute("src", url.href);
                else if (!/^data:image\//i.test(src)) el.removeAttribute("src");
                const width = parseInt(el.getAttribute("width") || "0", 10);
                const height = parseInt(el.getAttribute("height") || "0", 10);
                // A tracking pixel, or nothing to show.
                if ((width && width <= 2) || (height && height <= 2) || (!el.getAttribute("src") && !el.getAttribute("srcset"))) {
                    el.remove();
                    continue;
                }
                if (width && width <= 48) el.setAttribute("class", "glyph");
            }
            if ((tag === "img" || tag === "source") && el.hasAttribute("srcset")) {
                const kept = el.getAttribute("srcset").split(",").map((s) => s.trim()).filter((s) => web(s.split(/\s+/)[0]));
                if (kept.length) el.setAttribute("srcset", kept.join(", "));
                else el.removeAttribute("srcset");
            }
        }

        // A table scrolls sideways on its own, not the page.
        for (const table of root.querySelectorAll("table")) {
            const wrap = doc.createElement("div");
            wrap.setAttribute("class", "table");
            table.replaceWith(wrap);
            wrap.appendChild(table);
        }

        // The title is said above the article already.
        const words = (s) => s.toLowerCase().replace(/\s+/g, " ").trim();
        const heading = root.querySelector("h1, h2");
        if (heading && title && words(heading.textContent) === words(title)) {
            const before = root.textContent.indexOf(heading.textContent);
            if (before >= 0 && before < 400) heading.remove();
        }
    }
    """#
}
