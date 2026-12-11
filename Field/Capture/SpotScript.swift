/// What Field runs in a page, in its own world, to read the words on screen
/// and to find them again. Both walk the page the way a browser looks for
/// a text directive: block by block, past what isn't shown.
enum SpotScript {
    /// `top` and `bottom` are the part of the document on screen. Gives the
    /// page's blocks down to the one after the last on screen, and the
    /// first and last whole words on screen as [block, word]; or null when
    /// no words are on screen.
    static let read = walk + """
    const list = blocks();
    const y = window.scrollY;
    const boxes = new Map();
    const box = el => {
        let r = boxes.get(el);
        if (!r) { r = el.getBoundingClientRect(); boxes.set(el, r); }
        return r;
    };
    // A header that stays put as the page scrolls isn't where you were.
    const pinned = el => {
        for (; el && el !== document.documentElement; el = el.parentElement) {
            const position = getComputedStyle(el).position;
            if (position === "fixed" || position === "sticky") return true;
        }
        return false;
    };
    const near = entry => {
        const r = box(entry.node.parentElement);
        return r.bottom + y >= top && r.top + y <= bottom && !pinned(entry.node.parentElement);
    };
    const range = document.createRange();
    const shown = (node, from, to) => {
        range.setStart(node, from);
        range.setEnd(node, to);
        const r = range.getClientRects()[0];
        return r && r.width > 0 && r.height > 0 && r.top + y >= top - 1 && r.bottom + y <= bottom + 1
            && r.right > 0 && r.left < window.innerWidth;
    };
    const wordAt = (block, at) => {
        const head = block.raw.slice(0, at);
        const count = (head.match(/\\S+/g) || []).length;
        return /\\S$/.test(head) ? count - 1 : count;
    };
    const find = backwards => {
        const order = backwards ? list.map((_, i) => list.length - 1 - i) : list.map((_, i) => i);
        for (const b of order) {
            const nodes = backwards ? list[b].nodes.slice().reverse() : list[b].nodes;
            for (const entry of nodes) {
                if (!near(entry)) continue;
                const words = [...entry.node.nodeValue.matchAll(/\\S+/g)];
                if (backwards) words.reverse();
                for (const word of words) {
                    if (shown(entry.node, word.index, word.index + word[0].length)) {
                        return [b, wordAt(list[b], entry.at + word.index)];
                    }
                }
            }
        }
        return null;
    };
    const first = find(false);
    if (!first) return null;
    let last = find(true);
    if (!last || last[0] < first[0] || (last[0] === first[0] && last[1] < first[1])) last = first;
    return { blocks: list.slice(0, last[0] + 2).map(b => b.text), first, last };
    """

    /// Scrolls the first line of `directive` ({prefix, start, end, suffix})
    /// to the top of the screen and marks the words for a moment. Gives
    /// whether they were found.
    static let show = find + """
    if (!range) return false;
    const line = range.getClientRects()[0] || range.getBoundingClientRect();
    window.scrollTo(0, Math.max(0, line.top + window.scrollY - 12));
    if (window.Highlight && window.CSS && CSS.highlights) {
        const style = document.createElement("style");
        const paint = alpha => { style.textContent = "::highlight(field-spot){background-color:rgba(255,204,0," + alpha + ")}"; };
        paint(0.4);
        (document.head || document.documentElement).appendChild(style);
        // Only where it starts: a whole screen of yellow is too loud for
        // a page that's just come back.
        CSS.highlights.set("field-spot", new Highlight(first));
        // Held, then faded: it says where you were, and gets out of the way.
        const began = performance.now() + 1600;
        const fade = now => {
            const gone = (now - began) / 500;
            if (gone < 1) {
                paint(0.4 * (1 - Math.max(0, gone)));
                requestAnimationFrame(fade);
            } else {
                CSS.highlights.delete("field-spot");
                style.remove();
            }
        };
        requestAnimationFrame(fade);
    }
    return true;
    """

    /// Whether the first line of `directive` is between `top` and `bottom`,
    /// the part of the document on screen. Null when the page hasn't the words.
    static let shown = find + """
    if (!range) return null;
    const line = range.getClientRects()[0] || range.getBoundingClientRect();
    const y = line.top + window.scrollY;
    return y >= top - 1 && y + line.height <= bottom + 1;
    """

    /// Finds `directive` as a browser would: `range` is its words and
    /// `first` the part of them in their first paragraph, or both null.
    private static let find = walk + """
    const list = blocks();
    const pattern = term => term.trim().split(/\\s+/).map(w => w.replace(/[.*+?^${}()|[\\]\\\\]/g, "\\\\$&")).join("\\\\s+");
    const before = (b, at) => {
        const head = list[b].raw.slice(0, at).trim();
        return head || (b > 0 ? list[b - 1].raw : "");
    };
    const after = (b, at) => {
        const tail = list[b].raw.slice(at).trim();
        return tail || (b + 1 < list.length ? list[b + 1].raw : "");
    };
    const locate = (term, fromBlock, fromAt, prefix, suffix) => {
        const leads = prefix && new RegExp(pattern(prefix) + "\\\\s*$", "i");
        const follows = suffix && new RegExp("^\\\\s*" + pattern(suffix), "i");
        for (let b = fromBlock; b < list.length; b++) {
            const search = new RegExp(pattern(term), "gi");
            search.lastIndex = b === fromBlock ? fromAt : 0;
            let found;
            while ((found = search.exec(list[b].raw))) {
                const end = found.index + found[0].length;
                if ((!leads || leads.test(before(b, found.index))) && (!follows || follows.test(after(b, end)))) {
                    return { b, start: found.index, end };
                }
                search.lastIndex = found.index + 1;
            }
        }
        return null;
    };
    const point = (b, at, closing) => {
        const nodes = list[b].nodes;
        let entry = nodes[0];
        for (const next of nodes) {
            if (closing ? next.at < at : next.at <= at) entry = next; else break;
        }
        return [entry.node, Math.min(at - entry.at, entry.node.nodeValue.length)];
    };
    const start = locate(directive.start, 0, 0, directive.prefix, directive.end ? null : directive.suffix);
    const end = start && directive.end ? locate(directive.end, start.b, start.end, null, directive.suffix) : start;
    let range = null, first = null;
    if (start && end) {
        range = document.createRange();
        range.setStart(...point(start.b, start.start, false));
        range.setEnd(...point(end.b, end.end, true));
        // Its first paragraph, or all of it when it has only the one.
        first = document.createRange();
        first.setStart(...point(start.b, start.start, false));
        first.setEnd(...point(start.b, end.b === start.b ? end.end : list[start.b].raw.length, true));
    }

    """

    /// The page's text as blocks: each a run of text nodes that share the
    /// nearest block-level element, with nothing but inline elements
    /// between them. `raw` is their text as written, `text` with its
    /// spaces collapsed, and `nodes` where each node starts in `raw`.
    /// Blocks with no words are left out.
    private static let walk = """
    const skipped = new Set(["SCRIPT", "STYLE", "NOSCRIPT", "TEMPLATE", "IFRAME", "TEXTAREA", "SELECT", "OPTION",
        "OBJECT", "EMBED", "VIDEO", "AUDIO", "CANVAS", "METER", "PROGRESS", "TITLE"]);
    const displays = new Map();
    const display = el => {
        let d = displays.get(el);
        if (d === undefined) { d = getComputedStyle(el).display; displays.set(el, d); }
        return d;
    };
    const inline = el => { const d = display(el); return d.startsWith("inline") || d === "contents" || d.startsWith("ruby"); };
    const owner = el => {
        while (el && el !== document.body && inline(el)) el = el.parentElement;
        return el;
    };
    const blocks = () => {
        const out = [];
        let current = null;
        if (!document.body) return out;
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
            acceptNode(node) {
                if (node.nodeType !== 1) return NodeFilter.FILTER_ACCEPT;
                if (skipped.has(node.tagName.toUpperCase())) return NodeFilter.FILTER_REJECT;
                const d = display(node);
                // An element with display: contents has no box, so only its children can say.
                if (d === "none" || (d !== "contents" && !node.checkVisibility({ visibilityProperty: true }))) {
                    return NodeFilter.FILTER_REJECT;
                }
                return NodeFilter.FILTER_ACCEPT;
            }
        });
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            if (node.nodeType === 1) {
                if (node.tagName === "BR" || !inline(node)) current = null;
                continue;
            }
            const own = owner(node.parentElement);
            if (!current || current.owner !== own) {
                current = { owner: own, raw: "", nodes: [] };
                out.push(current);
            }
            current.nodes.push({ node, at: current.raw.length });
            current.raw += node.nodeValue;
        }
        for (const block of out) block.text = block.raw.replace(/\\s+/g, " ").trim();
        return out.filter(block => block.text);
    };

    """
}
