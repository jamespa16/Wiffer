# Browser issues: live-site survey

Findings from loading 18 live sites in `/bin/browse` on 2026-12-12.
These are open issues, not fixes. When one is fixed, mark it here, and move
lasting notes to `ROADMAP.md` / `JS_ROADMAP.md` / `BUGS.md` as fits.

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
- No repo code was changed, so `--hosttest` and `./run.sh --test` were not run.

**Stability: no crashes or hangs.** Every site finished loading and the
browser survived every page. At the end the kernel heap was about 31 MiB
with no browser running.

## Results

| Site | Load | Resources | Verdict |
|---|---|---|---|
| https://example.com/ | 0.27 s | 1/1 | OK |
| https://en.wikipedia.org/wiki/Swift_(programming_language) | 5.7 s | 24/24 | OK: infobox, logo, links, 0 errors |
| https://news.ycombinator.com/ | 0.6 s | 5/5 | OK |
| https://lobste.rs/ | 1.0 s | 32/32 | OK |
| https://www.python.org/ | 1.7 s | 14/14 | OK |
| https://react.dev/ | 3.7 s | 57/57 | OK, 0 JS errors |
| https://developer.mozilla.org/en-US/docs/Web/JavaScript | 0.6 s | 23/23 | Readable; visually-hidden text drawn (#4) |
| https://www.bbc.com/news | 7.7 s | 97/97 | Readable; 5 errors, from ad and analytics scripts |
| https://tailwindcss.com/ | 2.7 s | 53/53 | Hero looks right; Next.js runtime error (#5) |
| https://www.apple.com/ | 4.9 s | 70/70 | Heading clipped (#6); 3 JS errors |
| https://www.rust-lang.org/ | 0.6 s | 16/16 | **Broken**: main content overlaps the footer (#6) |
| https://www.swift.org/ | 1.7 s | 16/16 | **Broken**: opaque noise over half the page (#3) |
| https://www.theguardian.com/international | 28.5 s | 160/160 | **Broken**: mostly empty grey blocks above the fold; slow (#7) |
| https://github.com/swiftlang/swift | 5.2 s | 68/68 | **Broken**: "Unable to load page" (#1, #2) |
| https://archive.org/ | 0.8 s | 23/23 | **Broken**: blank page (#1) |
| https://stackoverflow.com/questions | — | — | Blocked: Cloudflare "Just a moment..." check |
| https://www.npr.org/ | — | — | Blocked: Akamai "Access Denied" |
| https://www.craigslist.org/ | — | — | Blocked: connection reset by peer |

The three blocked sites refused the client. Their pages were never rendered,
so they tell us nothing about rendering.

## Issues

Ordered by impact.

### 1. `import()` only loads modules that were already fetched

`lib/browser/scripts.swift` (`runModule`, around line 725): the
`moduleRequestLoader` only returns source that is already in
`moduleSources`. Any other dynamic `import()` fails with
`Failed to fetch module <url> (dynamic import() of a module that was not
pre-fetched)`.

- archive.org: 8 errors. Every lazy chunk fails (`home-page`, `app-footer`,
  `ia-dropdown-search-bar`, ...), so the page body stays empty.
- GitHub: 12 of its 13 errors (`chunk-lazy-react-partial-*`,
  `chunk-lazy-element-*`). The React app shows "Unable to load page".

Fixing this needs an asynchronous module loader: fetch the module through
the loader, then settle the `import()` promise. This is the biggest gap.

### 2. No `crypto` global (Web Crypto)

`getRandomValues` and `randomUUID` are not implemented anywhere in `lib/`.

- `ReferenceError: crypto is not defined` on GitHub (in its core bundle,
  `core-*.js:136`), BBC and the Guardian (Criteo).
- Apple's `ac-analytics.js`: `Cannot read properties of undefined (reading
  'getRandomValues')`.

`crypto.getRandomValues` and `crypto.randomUUID` are cheap to add on top of
`getrandom`. `crypto.subtle` can wait.

### 3. `opacity` is ignored for `<img>` and background images

`lib/layout/paint.swift`, in the paint loop (around lines 336–372): the
`.image` and `.bgImage` cases call `imageBlend` without the alpha in
`it.color`, which holds the accumulated opacity. The `.svg` case right
after them does apply it.

swift.org gives several sections a `::before` overlay:
`background: url(/assets/images/noise.png); opacity: .04`. The noise PNG is
opaque, so Wiffer draws full-strength black-and-white static over the hero.

Fix: scale the source alpha by `it.color >> 24` in both cases. This affects
every `img { opacity: ... }` too.

### 4. Visually-hidden text is drawn

On MDN, the "(external)" labels after external links, and the search
label, are drawn over nearby text. They use the usual pattern:
`position: absolute; width: 1px; height: 1px; overflow: hidden;
white-space: nowrap; clip-path: inset(50%)`.

- `clip-path` is only parsed as SVG `url(#id)` (`lib/css/svgprops.swift`).
  `inset()` and the legacy `clip: rect(...)` are not supported.
- Even without `clip-path`, the 1×1 `overflow: hidden` box should clip its
  contents. That it does not may mean an absolutely positioned box doesn't
  clip its inline overflow, or that the 1 px size isn't applied.

The exact cause is not yet confirmed.

Related: the icons after MDN's external links leave gaps. These are
`mask-image` icons, which are a known gap.

### 5. `document.currentScript` is null for some scripts

tailwindcss.com: `Invariant: Expected document.currentScript to be a
<script> element. Received null instead` (from a Next.js chunk, as an
unhandled rejection).

`currentScript` is set in `JSDOMPage` (`lib/js-dom/jsdom_page.swift` around
line 213). It is probably not set for async scripts or for scripts
inserted by other scripts. Not yet confirmed.

### 6. Layout bugs (not yet investigated)

- **rust-lang.org:** the hero section ("Rust / A language empowering
  everyone...", the "GET STARTED" button and the version) gets no height.
  The footer is laid out over it. The site uses Tachyons utility classes
  with `flex-l`-style media-query variants.
- **apple.com:** the big "iPhone" hero heading is clipped to "iPh".
- **The Guardian:** the area above the fold is large empty grey blocks
  (probably ad slots and placeholders that scripts would fill), and the
  header navigation is missing.

### 7. Other

- **TLS:** some ad and analytics hosts fail with "Secure connection failed"
  (`ads.pubmatic.com`, `secure-us.imrworldwide.com`). This is probably the
  known missing TLS 1.2 support (see ROADMAP Phase 7 gaps).
- **Performance:** the Guardian took 28.5 s (160 resources, 6.7 MB). BBC
  took 7.7 s (8.2 MB). Wikipedia's 5.7 s is mostly style (3.2 s).
- **`&amp;` in a URL:** BBC requested
  `https://secure-us.imrworldwide.com/cgi-bin/m?ci=...&amp;cg=0&amp;...`
  as a script, with `&amp;` left undecoded. It is not yet known whether this
  is our entity decoding (`innerHTML` or `document.write` attributes) or the
  site's own string.
- **Other unexplained JS errors**, not triaged:
  - Apple: `TypeError: undefined is not a constructor`, from
    `endless-entertainment-gallery.built.js` and an inline script.
  - BBC turbopack chunk and the Guardian: `Cannot read properties of
    undefined (reading 'length')`.
  - BBC's Ozone prebid: `undefined is not a function`.
  - Stack Overflow's Cloudflare challenge script: `Cannot read properties of
    null or undefined`.

## Suggested order

1. #3 (opacity on images): small and clearly bounded.
2. #2 (`crypto.getRandomValues` / `randomUUID`): small.
3. #1 (async `import()`): the largest payoff (GitHub, archive.org, many
   framework sites).
4. #4 and #5, then the layout bugs in #6.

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
