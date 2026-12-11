// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import WebKit

/// What a link check runs in the page, in Field's own world (`Tab.world`),
/// so the page can't see it or feed it. One script listens from the start;
/// the other reads the page once, into the JSON `PageFacts` decodes.
enum LinkCheckScript {
    /// From the document's start: every load that fails, by host. The
    /// blocker's refusals fail like any other, so these are what it stopped.
    /// The timing buffer grows past its 250 so a busy page's weight adds up.
    static let listen = WKUserScript(source: """
        (() => {
          const failed = new Set();
          window.__fieldCheckFailed = failed;
          try { performance.setResourceTimingBufferSize(2000); } catch (e) {}
          addEventListener('error', (event) => {
            const el = event.target;
            if (!el || el === window) return;
            const src = el.currentSrc || el.src || el.href;
            if (typeof src !== 'string') return;
            try { failed.add(new URL(src, location.href).hostname); } catch (e) {}
          }, true);
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Tab.world)

    /// The page, read once. Bounded everywhere, so a huge page costs a few
    /// milliseconds in the throwaway web view and nothing anywhere else.
    static let read = """
        (() => {
          const host = (u) => { try { return new URL(u, location.href).hostname; } catch (e) { return null; } };
          const shown = (el) => {
            const r = el.getBoundingClientRect();
            if (r.width < 2 || r.height < 2) return false;
            const s = getComputedStyle(el);
            return s.visibility !== 'hidden' && s.display !== 'none' && parseFloat(s.opacity) > 0.05;
          };
          const names = (el, into) => {
            if (el.id) into.add(String(el.id).toLowerCase());
            for (const c of el.classList || []) into.add(c.toLowerCase());
          };

          const markers = new Set();
          let looked = 0;
          for (const el of document.querySelectorAll('[id],[class]')) {
            if (++looked > 5000 || markers.size > 3000) break;
            if (shown(el)) names(el, markers);
          }

          // What's fixed over the middle of the screen, and how much of it.
          const w = innerWidth, h = innerHeight, cover = [], seen = new Set();
          for (const [x, y] of [[0.5, 0.5], [0.5, 0.25], [0.5, 0.75], [0.25, 0.5], [0.75, 0.5]]) {
            for (const top of document.elementsFromPoint(w * x, h * y)) {
              let el = top;
              while (el && el !== document.body && el !== document.documentElement) {
                if (getComputedStyle(el).position === 'fixed') break;
                el = el.parentElement;
              }
              if (!el || el === document.body || el === document.documentElement || seen.has(el)) continue;
              seen.add(el);
              const r = el.getBoundingClientRect();
              const area = Math.max(0, Math.min(r.right, w) - Math.max(r.left, 0)) * Math.max(0, Math.min(r.bottom, h) - Math.max(r.top, 0));
              const own = new Set();
              names(el, own);
              for (let up = el.parentElement; up && up !== document.body; up = up.parentElement) names(up, own);
              let n = 0;
              for (const inner of el.querySelectorAll('[id],[class]')) { if (++n > 60) break; names(inner, own); }
              cover.push({ markers: [...own], coverage: area / (w * h) });
            }
          }

          const style = (el) => el ? getComputedStyle(el) : null;
          const html = style(document.documentElement), body = style(document.body);
          const scrollLocked = !!(html && html.overflowY === 'hidden') || !!(body && (body.overflowY === 'hidden' || body.position === 'fixed'));

          const entries = performance.getEntriesByType('navigation').concat(performance.getEntriesByType('resource'));
          const bytes = entries.reduce((sum, e) => sum + (e.transferSize || 0), 0);

          const text = document.body ? document.body.innerText || '' : '';
          const words = text.split(/\\s+/).filter(Boolean).length;

          const sources = [...document.querySelectorAll('script[src], iframe[src]')].map((el) => host(el.src)).filter(Boolean);
          const tier = document.querySelector('meta[property="article:content_tier"], meta[name="article:content_tier"]');

          return JSON.stringify({
            final: location.href,
            title: document.title || '',
            words,
            passwordFields: [...document.querySelectorAll('input[type=password]')].filter(shown).length,
            jsonLD: [...document.querySelectorAll('script[type="application/ld+json"]')].slice(0, 12).map((s) => (s.textContent || '').slice(0, 40000)),
            contentTier: tier ? tier.getAttribute('content') : null,
            scriptHosts: [...new Set(sources)].slice(0, 300),
            failedHosts: [...(window.__fieldCheckFailed || [])].slice(0, 300),
            bytes,
            requests: entries.length,
            markers: [...markers],
            frames: [...document.querySelectorAll('iframe')].map((f) => f.name).filter(Boolean).slice(0, 50),
            cover: cover.filter((c) => c.coverage > 0.2),
            scrollLocked,
          });
        })()
        """
}
