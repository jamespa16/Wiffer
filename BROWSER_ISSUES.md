# Browser issues: live-site survey

Findings from loading 18 live sites in `/bin/browse` on 2026-12-12.
Each issue is marked with its status. Lasting notes are in `ROADMAP.md`,
`JS_ROADMAP.md` and `SDK.md`.

## Method

- One desktop QEMU (`build/wiffer.iso`, KVM, SLIRP networking), driven
  through `tests/serial_session.py`'s `Session`.
- For each site, the driver ran `browse <url> &` from the shell. It waited for
  `browse: done` or `browse: error` (up to 240 s), then 12 s more so
  post-load scripts could run. It then took a screendump and checked with
  `ps` that the browser was still alive.
- Errors were taken from the browser's serial lines: `js error`,
  `subresource failed`, `browse: error`, `js stopped`, `css timeout` and the
  like.
- Default flags: JS on and `/etc/roots.der` (the Mozilla roots).

**Stability: no crashes or hangs.** Every site finished loading and the
browser survived every page. At the end the kernel heap was about 31 MiB
with no browser running.

## Status (2026-12-13)

All seven issues below were worked on. A re-run of the 18 sites after the fixes
(`build/live-sites-final/`) gives:

| Site | Before | After |
|---|---|---|
| https://example.com/ | OK | OK |
| https://en.wikipedia.org/wiki/Swift_(programming_language) | OK, 5.7 s | OK, 2.8 s |
| https://news.ycombinator.com/ | OK | OK |
| https://lobste.rs/ | OK | OK |
| https://www.python.org/ | OK | OK |
| https://react.dev/ | OK | OK, WebP images decode |
| https://developer.mozilla.org/en-US/docs/Web/JavaScript | hidden text drawn (#4) | OK: three-column layout, no stray labels |
| https://www.bbc.com/news | 5 errors | 2 errors (both the sites' own bugs, see below) |
| https://tailwindcss.com/ | Next.js runtime error (#5) | 1 error: `ReadableStream` (new, open) |
| https://www.apple.com/ | heading clipped, 3 JS errors | OK |
| https://www.rust-lang.org/ | **broken** (#6) | OK |
| https://www.swift.org/ | **broken** (#3) | OK |
| https://www.theguardian.com/international | **broken**, 28.5 s (#6, #7) | OK: header nav and cards above the fold, 1.6–7.4 s |
| https://github.com/swiftlang/swift | **broken** (#1, #2) | OK: the repo page renders, 0 errors |
| https://archive.org/ | **broken**: blank (#1) | OK: the home page renders |
| stackoverflow.com, npr.org, craigslist.org | blocked | still blocked (bot checks; nothing to render) |

In one of two runs, 91 Guardian image fetches from `i.guim.co.uk` failed with
"Connection failed". A rerun of that site alone had none: a network blip.

## Issues

### 1. `import()` only loads modules that were already fetched: FIXED

`import()` of an unfetched module now fetches it (and its static imports,
deduplicated) through the loader. The engine parks the import job and the
host resumes it (`realm.resumePendingImports()`). `<link rel=modulepreload>`
is fetched. Limits: 500 modules, 64 MiB of module source per page.
Open: a redirected module is keyed by its requested URL, not the final one.

### 2. No `crypto` global: FIXED

`crypto.getRandomValues` and `crypto.randomUUID` (js-web), from the getrandom
syscall. `crypto.subtle` is still undefined.

### 3. `opacity` is ignored for `<img>` and background images: FIXED

`imageBlend` takes an `alpha`; paint passes the accumulated opacity.

### 4. Visually-hidden text is drawn: FIXED

The cause was not clipping. MDN's label is
`content: "\200b" / " (external)"`. We rejected the `/ <alt text>` syntax, so
the fallback declaration drew " (external)". The parser now drops the alt
text. `clip-path: inset()` and legacy `clip: rect()` were added on the way.
MDN's search icon over the breadcrumb was a CSS Grid layout (now fixed by
grid, #6). Still open: `mask-image` icons (blank gaps after external links).

### 5. `document.currentScript` is null for some scripts: FIXED

`runScript` restored `currentScript` before the microtask checkpoint, so the
script's promise jobs saw null (Turbopack instantiates modules in them). The
checkpoint now runs first, as in HTML's "clean up after running script".

### 6. Layout bugs: FIXED

- rust-lang.org: `flex: 1` (basis `0%`) was treated as `0px` against an
  indefinite height. Column flexboxes now also fill their `min-height`.
- apple.com: every positioned box was a stacking context, so a later
  image covered the `z-index: 2` heading. Now per CSS 2.1 Appendix E.
  `transform` translations render (other functions are still ignored), and
  `z-index` applies to static flex and grid items.
- The Guardian: the masthead uses CSS Grid. Grid layout is now implemented
  (`lib/layout/grid.swift`; no `subgrid`, `masonry`, `order` or baseline
  alignment). The grey block at the top is an empty ad slot, as in other
  browsers.

### 7. Other

- **TLS: FIXED.** Both hosts were TLS-1.2-only. TLS 1.2 client added (ECDHE
  x25519/P-256/P-384; AES-GCM, ChaCha20-Poly1305; EMS; downgrade sentinel).
  Open: resumption, SHA-1 ServerKeyExchange signatures, FFDHE, Ed25519 certs.
- **Performance: FIXED.** Three causes. User-space heap blocks over 2 KiB
  each cost a `map()`/`unmap()`; they now come from reused arenas
  (libwiffer). A sheet change (`<style>`, `insertRule`) restyled the whole
  document; it now restyles what its rules match. Selector matching has an
  ancestor Bloom filter. Still open: the Guardian does a full restyle
  (~4,300 elements, 70–90 ms) about every frame after load, and Wikipedia
  still has three full restyles.
- **`&amp;` in a URL: not ours.** It is a literal string in BBC's
  `dotcom-analytics.js`, used as `new Image().src`. Real browsers request it
  the same way. Now that TLS 1.2 works, the response loads and gives a
  `SyntaxError` when run as a script; that is the site's bug too.
- **JS errors:**
  - Apple `undefined is not a constructor`: FIXED, `DOMMatrix` /
    `DOMMatrixReadOnly` / `WebKitCSSMatrix` added.
  - BBC and the Guardian `reading 'length'`: FIXED, `document.styleSheets`
    and `<style>.sheet` (with `insertRule`/`deleteRule` restyling) added.
    `<link>` sheets are still not exposed. Chartbeat on BBC still gives a
    `reading 'length'` error: not triaged.
  - BBC Ozone prebid `undefined is not a function`: not reproduced; may
    follow from `securepubads.g.doubleclick.net` failing to resolve.
  - Stack Overflow's Cloudflare challenge: not triaged.

### 8. WebP images could not be decoded: FIXED (new)

Found in the re-run (BBC, GitHub, react.dev). `lib/image` now decodes WebP:
VP8L lossless, VP8 lossy key frames, alpha, and the first frame of an
animation.

### 9. New open issues

- `ReadableStream is not defined` on tailwindcss.com (Streams API).
- `mask-image` is not supported (MDN's external-link icons).
- Two seeds of the incremental-restyle fuzzer fail (on `hn` rounds), the
  same way as before these changes.

## Reproducing

```
./build.sh
python3 tests/live_sites.py                 # the 18 sites above (the default list)
python3 tests/live_sites.py https://lobste.rs/ --out build/one-site
```

`tests/live_sites.py` (a manual tool, not part of `./run.sh --test`) writes
per-site serial logs, screendumps, `sheet.png` and `results.json` to
`build/live-sites/`, and prints one line per site. It uses KVM when
`/dev/kvm` is usable. It exits 1 only if the browser or QEMU died.
