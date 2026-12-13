#!/usr/bin/env python3
"""Load live websites in /bin/browse and report how each one did.

Usage:
    python3 tests/live_sites.py                      # the default site list
    python3 tests/live_sites.py https://example.com/ https://lobste.rs/
    python3 tests/live_sites.py --file sites.txt --out build/live-sites

This is a manual survey tool, not part of `./run.sh --test`. It needs real
internet access through QEMU's SLIRP network, and the results depend on the
sites (content changes, bot checks, outages). Run ./build.sh first.

One desktop QEMU boots. For each URL the tool runs `browse <url> &` in the
shell and waits for the browser's `browse: done` or `browse: error` serial
line (--timeout). It then reads --settle seconds more so post-load scripts
can run, checks with `ps` that the browser is still alive, takes a
screendump and kills the browser.

Written to --out (default build/live-sites/):
    NN.log         the URL, then the serial output while that site ran
    NN.png         a screendump (.ppm if Pillow is not installed)
    sheet.png      every screendump, scaled down (needs Pillow)
    results.json   one record per site: finished, alive, timings, title, errors

Exits 1 if the browser died on any site or QEMU stopped; otherwise 0,
including when sites log JS errors or block the client.

KVM is used when /dev/kvm is usable, unless WIFFER_KVM is set; without KVM,
pages load many times slower.
BROWSER_ISSUES.md has the findings of the first run.
"""
import argparse, json, os, re, sys, time

if "WIFFER_KVM" not in os.environ and os.access("/dev/kvm", os.R_OK | os.W_OK):
    os.environ["WIFFER_KVM"] = "1"  # read when serial_session is imported

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import serial_session as ss  # noqa: E402

try:
    from PIL import Image
except ImportError:
    Image = None

DEFAULT_SITES = [
    "https://example.com/",
    "https://en.wikipedia.org/wiki/Swift_(programming_language)",
    "https://news.ycombinator.com/",
    "https://lobste.rs/",
    "https://www.bbc.com/news",
    "https://www.theguardian.com/international",
    "https://github.com/swiftlang/swift",
    "https://developer.mozilla.org/en-US/docs/Web/JavaScript",
    "https://www.swift.org/",
    "https://www.rust-lang.org/",
    "https://www.python.org/",
    "https://react.dev/",
    "https://tailwindcss.com/",
    "https://www.apple.com/",
    "https://stackoverflow.com/questions",
    "https://archive.org/",
    "https://www.craigslist.org/",
    "https://www.npr.org/",
]

# Serial lines that mean something went wrong on the page.
ERROR_RE = re.compile(
    r"browse: (error|js error|js stopped|js budget|script stopped|subresource failed|css timeout|script not responding)"
    r"|: can't decode|panic|EXCEPTION")
DONE_RE = re.compile(r"browse: done \S+ in (\d+) ms .*?(\d+)/(\d+) resources, (\d+) bytes")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("urls", nargs="*", help="sites to load (default: a built-in list)")
    ap.add_argument("--file", help="read URLs from a file, one per line ('#' comments)")
    ap.add_argument("--out", default=os.path.join(ss.ROOT, "build", "live-sites"), help="output directory")
    ap.add_argument("--timeout", type=float, default=240.0, help="seconds to wait for a page to finish")
    ap.add_argument("--settle", type=float, default=12.0, help="seconds to keep reading after it finishes")
    ap.add_argument("--nojs", action="store_true", help="pass --nojs to the browser")
    opts = ap.parse_args()

    urls = list(opts.urls)
    if opts.file:
        with open(opts.file) as f:
            urls += [l.split("#", 1)[0].strip() for l in f if l.split("#", 1)[0].strip()]
    if not urls:
        urls = DEFAULT_SITES
    if not os.path.exists(ss.ISO):
        print(f"no {ss.ISO}: run ./build.sh first", file=sys.stderr)
        return 2
    os.makedirs(opts.out, exist_ok=True)

    s = ss.Session(monitor=True)
    results, failed = [], False
    try:
        boot = s.read_prompt(ss.boot_timeout(60.0))
        if not ss.PROMPT_RE.search(boot) or b"desktop: on" not in s.log:
            print("QEMU did not boot into the desktop:", repr(boot[-300:]), file=sys.stderr)
            return 1
        print(f"booted ({'KVM' if os.environ.get('WIFFER_KVM') == '1' else 'TCG'}); {len(urls)} site(s)", flush=True)

        def browsers():
            return re.findall(r"^\s*(\d+)\s+\d+\s+running\s+\d+\s+browse", s.command("ps", 20), re.M)

        def kill_all():
            for pid in browsers():
                s.command(f"kill {pid}", 20)
            for _ in range(20):
                if not browsers():
                    break
                time.sleep(0.25)

        flags = "--nojs " if opts.nojs else ""
        for i, url in enumerate(urls):
            kill_all()
            t0 = time.time()
            s.send(f"browse {flags}{url} &")
            got, deadline = b"", t0 + opts.timeout
            while time.time() < deadline and s.p.poll() is None:
                chunk = s.read_until(b"\n", max(0.1, deadline - time.time()))
                if not chunk:
                    continue
                got += chunk
                if re.search(rb"browse: (done|error) ", got) and got.endswith(b"\n"):
                    break
            got += s.read_until(b"\x00(never)", opts.settle)  # post-load scripts and timers
            text = got.decode(errors="replace")
            finished = "browse: done " in text
            alive = s.p.poll() is None and bool(browsers())

            shot = os.path.join(opts.out, f"{i:02d}.ppm")
            if s.p.poll() is None:
                s.screendump(shot, 20)
                if Image and os.path.exists(shot):
                    png = shot[:-4] + ".png"
                    Image.open(shot).save(png)
                    os.unlink(shot)
            with open(os.path.join(opts.out, f"{i:02d}.log"), "w") as f:
                f.write(url + "\n" + text)

            lines = text.splitlines()
            m = DONE_RE.search(text)
            titles = [l.split("title ", 1)[1].strip().strip("'") for l in lines if "browse: title '" in l]
            r = dict(url=url, finished=finished, alive=alive, wall_s=round(time.time() - t0, 1),
                     load_ms=int(m.group(1)) if m else None,
                     resources=f"{m.group(2)}/{m.group(3)}" if m else None,
                     bytes=int(m.group(4)) if m else None,
                     title=titles[-1] if titles else None,
                     errors=[l.strip() for l in lines if ERROR_RE.search(l)])
            results.append(r)
            failed |= not alive
            status = ("DIED" if not alive else f"{len(r['errors'])} error(s)" if r["errors"]
                      else "ok" if finished else "did not finish")
            print(f"{i:02d} {status:>16}  {r['load_ms'] or '-':>6} ms  {r['resources'] or '-':>7}  "
                  f"{url}  {r['title'] or ''}", flush=True)
            if s.p.poll() is not None:
                print("QEMU stopped", file=sys.stderr)
                failed = True
                break
        if s.p.poll() is None:
            kill_all()
    finally:
        with open(os.path.join(opts.out, "results.json"), "w") as f:
            json.dump(results, f, indent=1)
        s.close()

    if Image and results:
        shots = [os.path.join(opts.out, f"{i:02d}.png") for i in range(len(results))]
        shots = [Image.open(p) for p in shots if os.path.exists(p)]
        if shots:
            w, h = shots[0].size[0] // 3, shots[0].size[1] // 3
            cols = 3
            sheet = Image.new("RGB", (w * cols, h * ((len(shots) + cols - 1) // cols)), "white")
            for k, im in enumerate(shots):
                sheet.paste(im.resize((w, h)), ((k % cols) * w, (k // cols) * h))
            sheet.save(os.path.join(opts.out, "sheet.png"))
    print(f"results in {opts.out}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
