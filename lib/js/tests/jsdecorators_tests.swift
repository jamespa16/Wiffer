// T12: [[IsHTMLDDA]] objects and decorators (JS_ROADMAP.md). Scripts are
// checked plain and under gcEveryAllocation and are 9J gc-stress fuzz
// seeds. `dda` is a global made by JSRealm.newHTMLDDA.

let jsT12Cases: [(String, String)] = [
    // [[IsHTMLDDA]]: typeof, ToBoolean and == see undefined; nothing else does.
    ("[typeof dda, !dda, dda ? 1 : 2, dda == null, dda == undefined, null != dda, dda === undefined, dda == 0].join()",
     "undefined,true,2,true,true,false,false,false"),
    ("[dda ?? 'n', dda?.x, dda && 1, dda || 2, Object.is(dda, undefined), dda == dda].map(String).join()",
     "[object Function],undefined,[object Function],2,false,true"),
    ("function f(a = 'dflt') { return a } var { p = 'd' } = { p: dda }; [f(dda) === dda, p === dda, dda()].map(String).join()",
     "true,true,null"),
    ("var s = 0; switch (dda) { case undefined: s = 1; break; default: s = 2 } var x = dda; x ??= 3; [s, x === dda].join()", "2,true"),
    ("var o = { [Symbol.iterator]() { return { next() { return { done: false } }, return: dda } } }; try { for (var v of o) break; 'no' } catch (e) { e.name }",
     "TypeError"),
    // Decorators: methods, fields, auto-accessors, classes, metadata.
    ("function w(v, c) { return function () { return c.kind + ':' + v.call(this) } } class A { @w m() { return 1 } @w static s() { return 2 } @w #p() { return 3 } q() { return this.#p() } } var a = new A(); [a.m(), A.s(), a.q()].join()",
     "method:1,method:2,method:3"),
    ("function dbl(v, c) { return x => x * 2 } class A { @dbl f = 4; @dbl #g = 5; g() { return this.#g } @dbl static h = 6 } var a = new A(); [a.f, a.g(), A.h].join()",
     "8,10,12"),
    ("function acc(v, c) { return { get() { return v.get.call(this) + 1 }, set(x) { v.set.call(this, x * 10) }, init(x) { return x + 100 } } } class A { @acc accessor x = 1; accessor y = 2; static accessor #z = 3; static z() { return A.#z } } var a = new A(); var r = [a.x, a.y, A.z()]; a.x = 2; a.y = 5; r.concat(a.x, a.y).join()",
     "102,2,3,21,5"),
    ("var log = []; function d(n) { return function (v, c) { log.push(n + c.kind); c.addInitializer(function () { log.push('i' + n) }) } } @d('c') class A { @d('m') m() {} @d('s') static s() {} @d('f') f; } log.push('new'); new A(); log.join()",
     "smethod,mmethod,ffield,cclass,is,ic,new,im,if"),
    ("function meta(v, c) { c.metadata[c.name] = c.kind } @meta class A { @meta m() {} } class B extends A { @meta static t = 1 } var mb = B[Symbol.metadata]; [A[Symbol.metadata].A, A[Symbol.metadata].m, mb.t, mb.m, Object.getPrototypeOf(mb) === A[Symbol.metadata], Object.getOwnPropertyDescriptor(A, Symbol.metadata).writable].join()",
     "class,method,field,method,true,false"),
    ("var R = function () {}; function rep() { return R } @rep class A { static me() { return A } } [A === R, typeof A.me].join()", "true,undefined"),
    ("var saved; function g(v, c) { saved = c } class A { @g accessor #x = 7; } var a = new A(); var r = [saved.name, saved.private, saved.access.get(a), saved.access.has(a), saved.access.has({})]; saved.access.set(a, 8); r.concat(saved.access.get(a)).join()",
     "#x,true,7,true,false,8"),
    ("var c1; function g(v, c) { c1 = c } class A { @g m() {} } try { c1.addInitializer(function () {}); 'no' } catch (e) { e.name }", "TypeError"),
    ("try { class A { @(() => 1) m() {} } } catch (e) { e.name }", "TypeError"),
    ("try { @(() => ({})) class A {} } catch (e) { e.name }", "TypeError"),
    ("class P { accessor a; static accessor b = 1 } [Object.getOwnPropertySymbols(P).length, Object.getOwnPropertyDescriptor(P.prototype, 'a').get.name, P.b].join()", "0,get a,1"),
    ("class P { accessor a = 1 } try { Object.getOwnPropertyDescriptor(P.prototype, 'a').get.call({}) } catch (e) { e.name }", "TypeError"),
]

func jsT12Tests(_ t: Tests) {
    t.section("T12 IsHTMLDDA and decorators")
    let rt = JSRuntime()
    for stress in [false, true] {
        for (src, want) in jsT12Cases {
            let realm = rt.makeRealm()
            jsT12InstallDDA(realm)
            realm.heap.gcEveryAllocation = stress
            t.equal(realm.evaluateToString(src), want, (stress ? "[gc] " : "") + src)
        }
    }
    // A host call behaviour (document.all(name) style).
    let realm = rt.makeRealm()
    let all = realm.newHTMLDDA(call: { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        args.count == 0 ? .null : try realm.toStringValue(args[0])
    })
    realm.defineGlobal("all", all)
    t.equal(realm.evaluateToString("[typeof all, all('x'), String(all()), Object.getPrototypeOf(all) === Object.prototype].join()"),
            "undefined,x,null,true", "newHTMLDDA with a host call")
}

func jsT12InstallDDA(_ realm: JSRealm) {
    let d = realm.newHTMLDDA()
    let r = realm.heap.root(d)
    realm.defineGlobal("dda", d)
    realm.heap.popRoots(to: r.slot)
}
