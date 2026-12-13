// Tests for jsdom_prelude.swift (9J): IntersectionObserver, ResizeObserver,
// PerformanceObserver and HTMLDocument on a page with a real layout engine.

func jsdomPreludeTests(_ t: Tests) {
    t.section("prelude observers")
    let p = JSDOMLayoutPage(t, """
        <!DOCTYPE html><style>body { margin: 0 } #a { height: 100px } #gap { height: 2000px } #b { height: 50px; width: 200px }</style>
        <body><div id=a></div><div id=gap></div><div id=b></div></body>
        """, width: 800, height: 600)
    func run(_ s: String) -> String {
        p.box.lines = []
        p.box.errors = []
        p.page.runScript(s, name: "prelude-test.js")
        p.settle()
        var out = p.box.lines
        for e in p.box.errors { out.append("ERR: " + e) }
        var r = ""
        for (i, l) in out.enumerated() { if i > 0 { r += "\n" }; r += l }
        return r
    }
    t.equal(run("""
        var seen = [];
        var io = new IntersectionObserver(function (es, o) {
          es.forEach(function (e) { seen.push(e.target.id + ':' + e.isIntersecting + ':' + e.intersectionRatio); });
          console.log(seen.join(' ') + ' ' + (o === io));
        }, { threshold: [0, 1] });
        io.observe(document.getElementById('a'));
        io.observe(document.getElementById('b'));
        """), "a:true:1 b:false:0 true", "IntersectionObserver: in view and out of view")
    t.equal(run("""
        document.getElementById('gap').style.height = '10px';
        window.dispatchEvent(new Event('resize'));
        """), "a:true:1 b:false:0 b:true:1 true", "IntersectionObserver: a change after a resize")
    t.equal(run("""
        var ro = new ResizeObserver(function (es) { console.log(es.map(function (e) { return e.contentRect.width + 'x' + e.contentRect.height; }).join(' ')); });
        ro.observe(document.getElementById('b'));
        """), "200x50", "ResizeObserver: the first size")
    t.equal(run("""
        document.getElementById('b').style.width = '300px';
        window.dispatchEvent(new Event('resize'));
        """), "300x50", "ResizeObserver: a new size")
    t.equal(run("""
        var po = new PerformanceObserver(function () { console.log('never'); });
        po.observe({ entryTypes: ['longtask'] });
        console.log(Array.isArray(PerformanceObserver.supportedEntryTypes), document instanceof HTMLDocument,
                    typeof IntersectionObserver.prototype.observe, Object.keys(window).indexOf('IntersectionObserver'));
        try { IntersectionObserver(function () {}) } catch (e) { console.log(e.name) }
        try { new IntersectionObserver(function () {}, { threshold: 2 }) } catch (e) { console.log(e.name) }
        """), "true true function -1\nTypeError\nRangeError", "PerformanceObserver, HTMLDocument, errors")
    t.equal(run("""
        navigator.serviceWorker.getRegistrations().then(function (r) { console.log('sw ' + r.length + ' ' + ('serviceWorker' in navigator)); });
        navigator.serviceWorker.register('/sw.js').catch(function (e) { console.log(e.name); });
        """), "sw 0 true\nNotSupportedError", "navigator.serviceWorker: no registrations, register() rejects")
    t.equal(run("""
        navigator.clipboard.writeText('copied').then(function () { return navigator.clipboard.readText(); })
          .then(function (s) { console.log(s + ' ' + typeof navigator.clipboard.read); });
        """), "copied function", "navigator.clipboard: a page-local clipboard")
    t.equal(run("""
        var m = new DOMMatrix('matrix(1, 0, 0, 1, 30, 40)');
        console.log(m.m41, m.m42, m.e, m.is2D, m.m11, m.m44, m.toString());
        var id = new DOMMatrix(''); var n = new DOMMatrix('none');
        console.log(id.isIdentity, n.isIdentity, new DOMMatrix().toString());
        var r = new DOMMatrix('rotate(90deg)');
        console.log(Math.round(r.a), Math.round(r.b), Math.round(r.c), Math.round(r.d));
        var s = new DOMMatrix('translate(10px, 20px) scale(2)');
        console.log(s.a, s.d, s.e, s.f);
        var m3 = new DOMMatrix('matrix3d(1,0,0,0, 0,1,0,0, 0,0,1,0, 5,6,7,1)');
        console.log(m3.is2D, m3.m43, m3.toString());
        var inv = s.inverse(); console.log(inv.a, inv.e, inv.f);
        console.log(new DOMMatrix().translate(3, 4).scale(2).toString(), WebKitCSSMatrix === DOMMatrix, m instanceof DOMMatrixReadOnly);
        console.log(Array.from(m3.toFloat32Array()).join(','));
        try { new DOMMatrix('bogus(1)') } catch (e) { console.log(e.name) }
        """), "30 40 30 true 1 1 matrix(1, 0, 0, 1, 30, 40)\ntrue true matrix(1, 0, 0, 1, 0, 0)\n0 1 -1 0\n2 2 10 20\nfalse 7 matrix3d(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 5, 6, 7, 1)\n0.5 -5 -10\nmatrix(2, 0, 0, 2, 3, 4) true true\n1,0,0,0,0,1,0,0,0,0,1,0,5,6,7,1\nSyntaxError", "DOMMatrix")
    p.page.tearDown()
}

/// style.sheet / document.styleSheets, and rules inserted into a <style>
/// element's sheet reaching layout (styled-components' speedy mode; the
/// BBC and the Guardian died on document.styleSheets being undefined).
func jsdomElementSheetTests(_ t: Tests) {
    t.section("style element sheets")
    let p = JSDOMLayoutPage(t, """
        <!DOCTYPE html><style id=s1>.a { color: red } @media print { .b { color: blue } }</style>
        <body><div class=a id=a>x</div><div class=z id=z>y</div></body>
        """, width: 800, height: 600)
    func run(_ s: String) -> String {
        p.box.lines = []
        p.box.errors = []
        p.page.runScript(s, name: "sheet-test.js")
        p.settle()
        var out = p.box.lines
        for e in p.box.errors { out.append("ERR: " + e) }
        var r = ""
        for (i, l) in out.enumerated() { if i > 0 { r += "\n" }; r += l }
        return r
    }
    t.equal(run("""
        var st = document.getElementById('s1');
        var sh = st.sheet;
        console.log(sh === st.sheet, sh.ownerNode === st, sh.cssRules.length, document.styleSheets.length, document.styleSheets[0] === sh);
        console.log(sh.cssRules[0].selectorText, sh.cssRules[1].type, typeof sh.insertRule);
        """), "true true 2 1 true\n.a 4 function", "style.sheet and document.styleSheets")
    t.equal(run("""
        var z = document.getElementById('z');
        console.log(getComputedStyle(z).color);
        var sh = document.styleSheets[0];
        var i = sh.insertRule('.z { color: rgb(0, 128, 0) }', sh.cssRules.length);
        console.log(i, sh.cssRules.length, getComputedStyle(z).color);
        sh.deleteRule(i);
        console.log(sh.cssRules.length, getComputedStyle(z).color);
        """), "rgb(0, 0, 0)\n2 3 rgb(0, 128, 0)\n2 rgb(0, 0, 0)", "insertRule on a style sheet restyles")
    t.equal(run("""
        var e = document.createElement('style');
        console.log(e.sheet, document.styleSheets.length);
        e.appendChild(document.createTextNode(''));
        document.head.appendChild(e);
        var sh = e.sheet;
        console.log(sh.cssRules.length, document.styleSheets.length, document.styleSheets[1] === sh);
        sh.insertRule('.a { color: rgb(1, 2, 3) }', 0);
        console.log(getComputedStyle(document.getElementById('a')).color);
        """), "null 1\n0 2 true\nrgb(1, 2, 3)", "an empty <style> gets a sheet once connected (speedy CSS-in-JS)")
    p.page.tearDown()
}
