// Small platform APIs written in JavaScript (ROADMAP Phase 9J), evaluated
// once per page after the bindings are installed. They are the ones real
// sites call unguarded at startup, where a missing global throws and takes
// the rest of a bundle with it (Wikipedia's Vector skin dies on
// `new IntersectionObserver`, its analytics on PerformanceObserver, and
// VisualEditor's init on `HTMLDocument`):
//
//   * IntersectionObserver: observe/unobserve/disconnect/takeRecords;
//     intersections of getBoundingClientRect() with the viewport (or the
//     root element's rect, grown by rootMargin in px), thresholds, entries
//     queued and delivered from a task after observe(), scroll and resize.
//   * ResizeObserver: the border box size from getBoundingClientRect(),
//     delivered after observe() and when it changes on resize or scroll.
//   * PerformanceObserver: accepted and never fires (no entry types).
//   * HTMLDocument: an alias of Document.
//   * navigator.serviceWorker: a container with no registrations whose
//     register() rejects (sites call it unguarded).
//   * navigator.clipboard: writeText/readText on a page-local string.
//   * DOMMatrix / DOMMatrixReadOnly / WebKitCSSMatrix: 4x4 transforms, CSS transform parsing.
//
// Nothing here can hang: work happens only in response to the page's own
// calls and events, each check is linear in the observed targets.

let jsdomPreludeSource = """
(function (g) {
  'use strict';
  function def(name, v) {
    if (!Object.prototype.hasOwnProperty.call(g, name)) Object.defineProperty(g, name, { value: v, writable: true, configurable: true });
  }
  if (typeof Document === 'function') def('HTMLDocument', Document);

  var observers = [];
  var pending = false;
  function schedule() {
    if (pending) return;
    pending = true;
    setTimeout(function () {
      pending = false;
      var list = observers.slice();
      for (var i = 0; i < list.length; i++) list[i]._check();
    }, 0);
  }
  g.addEventListener('scroll', schedule, true);
  g.addEventListener('resize', schedule);

  function px(s) { var n = parseFloat(s); return isNaN(n) ? 0 : n; }
  function margins(s) {
    var p = String(s || '0px').trim().split(/\\s+/).map(px);
    if (p.length === 1) return [p[0], p[0], p[0], p[0]];
    if (p.length === 2) return [p[0], p[1], p[0], p[1]];
    if (p.length === 3) return [p[0], p[1], p[2], p[1]];
    return [p[0], p[1], p[2], p[3]];
  }
  function rect(t, r, b, l) {
    return { top: t, right: r, bottom: b, left: l, x: l, y: t, width: Math.max(0, r - l), height: Math.max(0, b - t) };
  }

  function IntersectionObserver(callback, options) {
    if (!(this instanceof IntersectionObserver)) throw new TypeError("Failed to construct 'IntersectionObserver': Please use the 'new' operator");
    if (typeof callback !== 'function') throw new TypeError("Failed to construct 'IntersectionObserver': parameter 1 is not of type 'Function'.");
    options = options || {};
    var th = options.threshold === undefined ? [0] : [].concat(options.threshold);
    for (var i = 0; i < th.length; i++) {
      th[i] = +th[i];
      if (!(th[i] >= 0 && th[i] <= 1)) throw new RangeError('Threshold values must be numbers between 0 and 1');
    }
    th.sort(function (a, b) { return a - b; });
    Object.defineProperty(this, '_s', { value: { cb: callback, targets: [], prev: [], records: [], margin: margins(options.rootMargin) } });
    this.root = options.root || null;
    this.rootMargin = String(options.rootMargin || '0px');
    this.thresholds = th;
  }
  IntersectionObserver.prototype.observe = function (el) {
    var s = this._s;
    if (s.targets.indexOf(el) >= 0) return;
    s.targets.push(el);
    s.prev.push(-1);
    if (observers.indexOf(this) < 0) observers.push(this);
    schedule();
  };
  IntersectionObserver.prototype.unobserve = function (el) {
    var s = this._s, i = s.targets.indexOf(el);
    if (i >= 0) { s.targets.splice(i, 1); s.prev.splice(i, 1); }
  };
  IntersectionObserver.prototype.disconnect = function () {
    this._s.targets = []; this._s.prev = [];
    var i = observers.indexOf(this);
    if (i >= 0) observers.splice(i, 1);
  };
  IntersectionObserver.prototype.takeRecords = function () {
    var r = this._s.records; this._s.records = []; return r;
  };
  IntersectionObserver.prototype._check = function () {
    var s = this._s, m = s.margin, root;
    if (this.root && this.root.getBoundingClientRect) {
      var rr = this.root.getBoundingClientRect();
      root = rect(rr.top - m[0], rr.right + m[1], rr.bottom + m[2], rr.left - m[3]);
    } else {
      root = rect(-m[0], g.innerWidth + m[1], g.innerHeight + m[2], -m[3]);
    }
    var now = g.performance ? g.performance.now() : 0;
    for (var i = 0; i < s.targets.length; i++) {
      var el = s.targets[i];
      var b = el.getBoundingClientRect();
      var connected = el.isConnected;
      var t = Math.max(b.top, root.top), l = Math.max(b.left, root.left);
      var bo = Math.min(b.bottom, root.bottom), ri = Math.min(b.right, root.right);
      var hit = connected && bo >= t && ri >= l;
      var inter = hit ? rect(t, ri, bo, l) : rect(0, 0, 0, 0);
      var area = b.width * b.height;
      var ratio = hit ? (area > 0 ? (inter.width * inter.height) / area : 1) : 0;
      var idx = -1;
      for (var k = 0; k < this.thresholds.length; k++) if (ratio >= this.thresholds[k]) idx = k;
      var state = hit ? idx + 1 : 0;
      if (state === s.prev[i]) continue;
      s.prev[i] = state;
      s.records.push({ time: now, target: el, rootBounds: root, boundingClientRect: b, intersectionRect: inter,
                       isIntersecting: hit, intersectionRatio: ratio, isVisible: false });
    }
    if (s.records.length) {
      var recs = this.takeRecords();
      s.cb.call(this, recs, this);
    }
  };

  function ResizeObserver(callback) {
    if (!(this instanceof ResizeObserver)) throw new TypeError("Failed to construct 'ResizeObserver': Please use the 'new' operator");
    if (typeof callback !== 'function') throw new TypeError("Failed to construct 'ResizeObserver': parameter 1 is not of type 'Function'.");
    Object.defineProperty(this, '_s', { value: { cb: callback, targets: [], sizes: [] } });
  }
  ResizeObserver.prototype.observe = function (el) {
    var s = this._s;
    if (s.targets.indexOf(el) >= 0) return;
    s.targets.push(el);
    s.sizes.push(null);
    if (observers.indexOf(this) < 0) observers.push(this);
    schedule();
  };
  ResizeObserver.prototype.unobserve = function (el) {
    var s = this._s, i = s.targets.indexOf(el);
    if (i >= 0) { s.targets.splice(i, 1); s.sizes.splice(i, 1); }
  };
  ResizeObserver.prototype.disconnect = function () {
    this._s.targets = []; this._s.sizes = [];
    var i = observers.indexOf(this);
    if (i >= 0) observers.splice(i, 1);
  };
  ResizeObserver.prototype._check = function () {
    var s = this._s, entries = [];
    for (var i = 0; i < s.targets.length; i++) {
      var el = s.targets[i], b = el.getBoundingClientRect();
      var key = b.width + 'x' + b.height;
      if (key === s.sizes[i]) continue;
      s.sizes[i] = key;
      var size = [{ inlineSize: b.width, blockSize: b.height }];
      entries.push({ target: el, contentRect: rect(0, b.width, b.height, 0), borderBoxSize: size, contentBoxSize: size,
                     devicePixelContentBoxSize: size });
    }
    if (entries.length) s.cb.call(this, entries, this);
  };

  function PerformanceObserver(callback) {
    if (!(this instanceof PerformanceObserver)) throw new TypeError("Failed to construct 'PerformanceObserver': Please use the 'new' operator");
    if (typeof callback !== 'function') throw new TypeError("Failed to construct 'PerformanceObserver': parameter 1 is not of type 'Function'.");
  }
  PerformanceObserver.prototype.observe = function () {};
  PerformanceObserver.prototype.disconnect = function () {};
  PerformanceObserver.prototype.takeRecords = function () { return []; };
  Object.defineProperty(PerformanceObserver, 'supportedEntryTypes', { value: Object.freeze([]), configurable: true });

  // No service workers: a container whose register() rejects and which has
  // no registrations (preactjs.com calls getRegistrations() unguarded).
  if (g.navigator && !g.navigator.serviceWorker) {
    var sw = {
      controller: null,
      ready: new Promise(function () {}),
      register: function () { return Promise.reject(new DOMException('Service workers are not supported', 'NotSupportedError')); },
      getRegistration: function () { return Promise.resolve(undefined); },
      getRegistrations: function () { return Promise.resolve([]); },
      startMessages: function () {},
      addEventListener: function () {},
      removeEventListener: function () {},
      oncontrollerchange: null, onmessage: null, onmessageerror: null
    };
    Object.defineProperty(g.navigator, 'serviceWorker', { value: sw, configurable: true, enumerable: true });
  }

  // A page-local clipboard ('clipboard' in navigator was true but the value
  // undefined; GitHub's copy buttons call navigator.clipboard.read).
  if (g.navigator && !g.navigator.clipboard) {
    var clip = '';
    var cb = {
      writeText: function (t) { clip = String(t); return Promise.resolve(); },
      readText: function () { return Promise.resolve(clip); },
      write: function () { return Promise.resolve(); },
      read: function () { return Promise.resolve([]); },
      addEventListener: function () {},
      removeEventListener: function () {}
    };
    Object.defineProperty(g.navigator, 'clipboard', { value: cb, configurable: true, enumerable: true });
  }


  // DOMMatrix / DOMMatrixReadOnly / WebKitCSSMatrix (apple.com's animation
  // library does `new DOMMatrix(getComputedStyle(el).transform)` at load).
  // Column-major 4x4 in a WeakMap; m<col><row>, so a = m11, b = m12,
  // c = m21, d = m22, e = m41, f = m42.
  var mstore = new WeakMap();
  function ident() { return [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]; }
  function mmul(A, B) {
    var R = new Array(16);
    for (var c = 0; c < 4; c++) for (var r = 0; r < 4; r++) {
      var v = 0;
      for (var k = 0; k < 4; k++) v += A[k * 4 + r] * B[c * 4 + k];
      R[c * 4 + r] = v;
    }
    return R;
  }
  function minv(m) {
    var a = m.slice(), b = ident();
    for (var i = 0; i < 4; i++) {
      var p = i, best = Math.abs(a[i * 4 + i]);
      for (var j = i + 1; j < 4; j++) if (Math.abs(a[i * 4 + j]) > best) { best = Math.abs(a[i * 4 + j]); p = j; }
      if (best === 0 || !isFinite(best)) return null;
      if (p !== i) for (var c = 0; c < 4; c++) {
        var t = a[c * 4 + i]; a[c * 4 + i] = a[c * 4 + p]; a[c * 4 + p] = t;
        t = b[c * 4 + i]; b[c * 4 + i] = b[c * 4 + p]; b[c * 4 + p] = t;
      }
      var d = a[i * 4 + i];
      for (var c2 = 0; c2 < 4; c2++) { a[c2 * 4 + i] /= d; b[c2 * 4 + i] /= d; }
      for (var j2 = 0; j2 < 4; j2++) {
        if (j2 === i) continue;
        var f = a[i * 4 + j2];
        if (f === 0) continue;
        for (var c3 = 0; c3 < 4; c3++) { a[c3 * 4 + j2] -= f * a[c3 * 4 + i]; b[c3 * 4 + j2] -= f * b[c3 * 4 + i]; }
      }
    }
    return b;
  }
  function trans(x, y, z) { var m = ident(); m[12] = x; m[13] = y; m[14] = z; return m; }
  function scal(x, y, z) { var m = ident(); m[0] = x; m[5] = y; m[10] = z; return m; }
  function rotAxis(ax, deg) {
    var r = deg * Math.PI / 180, c = Math.cos(r), s = Math.sin(r), m = ident();
    if (ax === 2) { m[0] = c; m[1] = s; m[4] = -s; m[5] = c; }
    else if (ax === 1) { m[0] = c; m[2] = -s; m[8] = s; m[10] = c; }
    else { m[5] = c; m[6] = s; m[9] = -s; m[10] = c; }
    return m;
  }
  function angle(tok) {
    var m = /^([-+]?[0-9.]*(?:[eE][-+]?[0-9]+)?)(deg|rad|grad|turn)?$/.exec(tok);
    if (!m) return NaN;
    var n = parseFloat(m[1] === '' ? '0' : m[1]);
    switch (m[2]) { case 'rad': return n * 180 / Math.PI; case 'grad': return n * 0.9; case 'turn': return n * 360; default: return n; }
  }
  function len(tok) { var n = parseFloat(tok); return isNaN(n) ? NaN : n; }
  function parseTransform(str) {
    var m = ident();
    str = String(str).trim();
    if (str === '' || str === 'none') return m;
    var re = /\\s*([a-zA-Z0-9]+)\\(([^)]*)\\)\\s*/g, pos = 0, g2;
    while ((g2 = re.exec(str)) !== null) {
      if (g2.index !== pos) throw new SyntaxError("Failed to construct 'DOMMatrix': Failed to parse '" + str + "'.");
      pos = re.lastIndex;
      var name = g2[1].toLowerCase(), args = g2[2].trim().split(/\\s*,\\s*|\\s+/).filter(function (x) { return x !== ''; }), t = null, n, v;
      if (args.length > 16) throw new SyntaxError('too many arguments');
      if (name === 'matrix' && args.length === 6) {
        v = args.map(len); t = ident(); t[0] = v[0]; t[1] = v[1]; t[4] = v[2]; t[5] = v[3]; t[12] = v[4]; t[13] = v[5];
      } else if (name === 'matrix3d' && args.length === 16) { t = args.map(len); }
      else if (name === 'translate' || name === 'translate3d') { t = trans(len(args[0]), args.length > 1 ? len(args[1]) : 0, args.length > 2 ? len(args[2]) : 0); }
      else if (name === 'translatex') t = trans(len(args[0]), 0, 0);
      else if (name === 'translatey') t = trans(0, len(args[0]), 0);
      else if (name === 'translatez') t = trans(0, 0, len(args[0]));
      else if (name === 'scale' || name === 'scale3d') { n = len(args[0]); t = scal(n, args.length > 1 ? len(args[1]) : n, args.length > 2 ? len(args[2]) : (name === 'scale3d' ? n : 1)); }
      else if (name === 'scalex') t = scal(len(args[0]), 1, 1);
      else if (name === 'scaley') t = scal(1, len(args[0]), 1);
      else if (name === 'scalez') t = scal(1, 1, len(args[0]));
      else if (name === 'rotate' || name === 'rotatez') t = rotAxis(2, angle(args[0]));
      else if (name === 'rotatex') t = rotAxis(0, angle(args[0]));
      else if (name === 'rotatey') t = rotAxis(1, angle(args[0]));
      else if (name === 'skewx') { t = ident(); t[4] = Math.tan(angle(args[0]) * Math.PI / 180); }
      else if (name === 'skewy') { t = ident(); t[1] = Math.tan(angle(args[0]) * Math.PI / 180); }
      else if (name === 'skew') { t = ident(); t[4] = Math.tan(angle(args[0]) * Math.PI / 180); if (args.length > 1) t[1] = Math.tan(angle(args[1]) * Math.PI / 180); }
      if (t === null) throw new SyntaxError("Failed to construct 'DOMMatrix': Failed to parse '" + str + "'.");
      m = mmul(m, t);
    }
    if (pos !== str.length) throw new SyntaxError("Failed to construct 'DOMMatrix': Failed to parse '" + str + "'.");
    return m;
  }
  function is2D(m) {
    return m[2] === 0 && m[3] === 0 && m[6] === 0 && m[7] === 0 && m[8] === 0 && m[9] === 0 && m[10] === 1 && m[11] === 0 && m[14] === 0 && m[15] === 1;
  }
  var twoD = new WeakMap();
  function init(self, v) {
    var m;
    if (v === undefined || v === null) m = ident();
    else if (typeof v === 'string') m = parseTransform(v);
    else if (typeof v === 'object' && typeof v.length === 'number' && (v.length === 6 || v.length === 16)) {
      var a = Array.prototype.slice.call(v).map(Number);
      if (a.length === 6) { m = ident(); m[0] = a[0]; m[1] = a[1]; m[4] = a[2]; m[5] = a[3]; m[12] = a[4]; m[13] = a[5]; } else m = a;
    } else throw new TypeError("Failed to construct 'DOMMatrix': The provided value is not of type '(DOMString or sequence<unrestricted double>)'.");
    mstore.set(self, m);
    twoD.set(self, is2D(m) && !(typeof v === 'string' && /3d|rotate[xy]|translatez|scalez/i.test(v)) && !(v && v.length === 16));
  }
  function DOMMatrixReadOnly(v) {
    if (!(this instanceof DOMMatrixReadOnly)) throw new TypeError("Failed to construct 'DOMMatrixReadOnly': Please use the 'new' operator");
    init(this, v);
  }
  function DOMMatrix(v) {
    if (!(this instanceof DOMMatrix)) throw new TypeError("Failed to construct 'DOMMatrix': Please use the 'new' operator");
    init(this, v);
  }
  DOMMatrix.prototype = Object.create(DOMMatrixReadOnly.prototype, { constructor: { value: DOMMatrix, writable: true, configurable: true } });
  Object.setPrototypeOf(DOMMatrix, DOMMatrixReadOnly);
  function M(self) {
    var m = mstore.get(self);
    if (!m) throw new TypeError('Illegal invocation');
    return m;
  }
  var names = { a: 0, b: 1, c: 4, d: 5, e: 12, f: 13 };
  for (var col = 1; col <= 4; col++) for (var row = 1; row <= 4; row++) names['m' + col + row] = (col - 1) * 4 + (row - 1);
  Object.keys(names).forEach(function (k) {
    var i = names[k], three = i !== 0 && i !== 1 && i !== 4 && i !== 5 && i !== 12 && i !== 13;
    Object.defineProperty(DOMMatrixReadOnly.prototype, k, { get: function () { return M(this)[i]; }, enumerable: true, configurable: true });
    Object.defineProperty(DOMMatrix.prototype, k, {
      get: function () { return M(this)[i]; },
      set: function (v) { var m = M(this); m[i] = +v; if (three && m[i] !== (i === 10 || i === 15 ? 1 : 0)) twoD.set(this, false); },
      enumerable: true, configurable: true
    });
  });
  Object.defineProperty(DOMMatrixReadOnly.prototype, 'is2D', { get: function () { M(this); return twoD.get(this); }, enumerable: true, configurable: true });
  Object.defineProperty(DOMMatrixReadOnly.prototype, 'isIdentity', {
    get: function () { var m = M(this), id = ident(); for (var i = 0; i < 16; i++) if (m[i] !== id[i]) return false; return true; },
    enumerable: true, configurable: true
  });
  function make(Ctor, m, flat) { var r = new Ctor(); mstore.set(r, m); twoD.set(r, flat && is2D(m)); return r; }
  function other(o) { return o === undefined ? ident() : M(o instanceof DOMMatrixReadOnly ? o : new DOMMatrix(o)).slice(); }
  function num(v, d) { return v === undefined ? d : +v; }
  function mutate(self, m, flat) { mstore.set(self, m); twoD.set(self, flat); return self; }
  function xlate(m, tx, ty, tz) { return mmul(m, trans(num(tx, 0), num(ty, 0), num(tz, 0))); }
  function scl(m, sx, sy, sz, ox, oy, oz) {
    sx = num(sx, 1); sy = num(sy, sx); sz = num(sz, 1); ox = num(ox, 0); oy = num(oy, 0); oz = num(oz, 0);
    return mmul(mmul(mmul(m, trans(ox, oy, oz)), scal(sx, sy, sz)), trans(-ox, -oy, -oz));
  }
  function rot(m, x, y, z) {
    if (y === undefined && z === undefined) { z = x; x = 0; y = 0; }
    x = num(x, 0); y = num(y, 0); z = num(z, 0);
    return mmul(mmul(mmul(m, rotAxis(2, z)), rotAxis(1, y)), rotAxis(0, x));
  }
  var P = DOMMatrixReadOnly.prototype, W = DOMMatrix.prototype;
  P.multiply = function (o) { return make(DOMMatrix, mmul(M(this), other(o)), twoD.get(this)); };
  P.translate = function (x, y, z) { return make(DOMMatrix, xlate(M(this), x, y, z), twoD.get(this) && !z); };
  P.scale = function (x, y, z, ox, oy, oz) { return make(DOMMatrix, scl(M(this), x, y, z, ox, oy, oz), twoD.get(this) && num(z, 1) === 1); };
  P.scale3d = function (s, ox, oy, oz) { return make(DOMMatrix, scl(M(this), s, s, s, ox, oy, oz), false); };
  P.rotate = function (x, y, z) { return make(DOMMatrix, rot(M(this), x, y, z), twoD.get(this) && y === undefined && z === undefined); };
  P.rotateAxisAngle = function (x, y, z, a) {
    x = num(x, 0); y = num(y, 0); z = num(z, 0);
    var l = Math.sqrt(x * x + y * y + z * z), t = ident();
    if (l !== 0) {
      x /= l; y /= l; z /= l;
      var r = num(a, 0) * Math.PI / 180, c = Math.cos(r), s = Math.sin(r), k = 1 - c;
      t = [c + x * x * k, y * x * k + z * s, z * x * k - y * s, 0, x * y * k - z * s, c + y * y * k, z * y * k + x * s, 0, x * z * k + y * s, y * z * k - x * s, c + z * z * k, 0, 0, 0, 0, 1];
    }
    return make(DOMMatrix, mmul(M(this), t), false);
  };
  P.rotateFromVector = function (x, y) { return make(DOMMatrix, rot(M(this), (x === 0 && y === 0) ? 0 : Math.atan2(num(y, 0), num(x, 0)) * 180 / Math.PI), twoD.get(this)); };
  P.skewX = function (d) { var t = ident(); t[4] = Math.tan(num(d, 0) * Math.PI / 180); return make(DOMMatrix, mmul(M(this), t), twoD.get(this)); };
  P.skewY = function (d) { var t = ident(); t[1] = Math.tan(num(d, 0) * Math.PI / 180); return make(DOMMatrix, mmul(M(this), t), twoD.get(this)); };
  P.flipX = function () { return make(DOMMatrix, mmul(M(this), scal(-1, 1, 1)), twoD.get(this)); };
  P.flipY = function () { return make(DOMMatrix, mmul(M(this), scal(1, -1, 1)), twoD.get(this)); };
  P.inverse = function () {
    var i = minv(M(this));
    if (!i) { var n = []; for (var k = 0; k < 16; k++) n.push(NaN); return make(DOMMatrix, n, false); }
    return make(DOMMatrix, i, twoD.get(this));
  };
  P.transformPoint = function (p) {
    p = p || {};
    var m = M(this), x = num(p.x, 0), y = num(p.y, 0), z = num(p.z, 0), w = num(p.w, 1);
    var o = [0, 0, 0, 0];
    for (var r = 0; r < 4; r++) o[r] = m[r] * x + m[4 + r] * y + m[8 + r] * z + m[12 + r] * w;
    return typeof DOMPoint === 'function' ? new DOMPoint(o[0], o[1], o[2], o[3]) : { x: o[0], y: o[1], z: o[2], w: o[3] };
  };
  P.toFloat32Array = function () { return new Float32Array(M(this)); };
  P.toFloat64Array = function () { return new Float64Array(M(this)); };
  P.toJSON = function () {
    var o = {}, m = M(this);
    Object.keys(names).forEach(function (k) { o[k] = m[names[k]]; });
    o.is2D = twoD.get(this); o.isIdentity = this.isIdentity;
    return o;
  };
  P.toString = function () {
    var m = M(this);
    if (!twoD.get(this)) return 'matrix3d(' + m.join(', ') + ')';
    return 'matrix(' + [m[0], m[1], m[4], m[5], m[12], m[13]].join(', ') + ')';
  };
  W.multiplySelf = function (o) { return mutate(this, mmul(M(this), other(o)), twoD.get(this) && is2D(other(o))); };
  W.preMultiplySelf = function (o) { var q = other(o); return mutate(this, mmul(q, M(this)), twoD.get(this) && is2D(q)); };
  W.translateSelf = function (x, y, z) { return mutate(this, xlate(M(this), x, y, z), twoD.get(this) && !z); };
  W.scaleSelf = function (x, y, z, ox, oy, oz) { return mutate(this, scl(M(this), x, y, z, ox, oy, oz), twoD.get(this) && num(z, 1) === 1); };
  W.scale3dSelf = function (s, ox, oy, oz) { return mutate(this, scl(M(this), s, s, s, ox, oy, oz), false); };
  W.rotateSelf = function (x, y, z) { return mutate(this, rot(M(this), x, y, z), twoD.get(this) && y === undefined && z === undefined); };
  W.skewXSelf = function (d) { var t = ident(); t[4] = Math.tan(num(d, 0) * Math.PI / 180); return mutate(this, mmul(M(this), t), twoD.get(this)); };
  W.skewYSelf = function (d) { var t = ident(); t[1] = Math.tan(num(d, 0) * Math.PI / 180); return mutate(this, mmul(M(this), t), twoD.get(this)); };
  W.invertSelf = function () {
    var i = minv(M(this));
    if (!i) { var n = []; for (var k = 0; k < 16; k++) n.push(NaN); return mutate(this, n, false); }
    return mutate(this, i, twoD.get(this));
  };
  W.setMatrixValue = function (s) { init(this, String(s)); return this; };
  DOMMatrixReadOnly.fromMatrix = function (o) { var r = new DOMMatrixReadOnly(); mstore.set(r, other(o)); twoD.set(r, is2D(mstore.get(r))); return r; };
  DOMMatrix.fromMatrix = function (o) { return make(DOMMatrix, other(o), true); };
  DOMMatrixReadOnly.fromFloat32Array = DOMMatrixReadOnly.fromFloat64Array = function (a) { var r = new DOMMatrixReadOnly(a); return r; };
  DOMMatrix.fromFloat32Array = DOMMatrix.fromFloat64Array = function (a) { return new DOMMatrix(a); };
  def('DOMMatrixReadOnly', DOMMatrixReadOnly);
  def('DOMMatrix', DOMMatrix);
  def('WebKitCSSMatrix', DOMMatrix);

  def('IntersectionObserver', IntersectionObserver);
  def('ResizeObserver', ResizeObserver);
  def('PerformanceObserver', PerformanceObserver);
})(globalThis);
"""
