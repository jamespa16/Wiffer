// Accesses to members of members, by way of values of every kind.
struct Pt { var x = 0; var a: [Int] = []; var m: Int { get { 1 } set { } }; mutating func mu() {}; func re() -> Int { x } }
struct NP: ~Copyable { var x = 0; var a: [Int] = []; var m: Int { get { 1 } set { } }; mutating func mu() {}; borrowing func re() -> Int { x } }
final class Buf { var x = 0; var a: [Int] = []; var m: Int { get { 1 } set { } }; func mu() {}; func re() -> Int { x } }
func use(_ x: Int) {}; func io(_ x: inout Int) {}
struct SC { let o: Buf; var s = Pt(); var ob: Buf; var c: Buf { o }; var q: Pt { get { Pt() } set { } }; var g: Pt { Pt() }; var rw: Pt { _read { yield s } _modify { yield &s } }; var rd: Pt { _read { yield s } }; var ws: Pt = Pt() { didSet { } }; var os: Pt? = nil; var oo: Buf? = nil; var oc: Buf? { nil }; var oq: Pt? { get { nil } set { } }; var t = (Pt(), 1); var ar: [Pt] = []; unowned(unsafe) var u: Buf; subscript(i: Int) -> Pt { get { Pt() } set { } }; subscript(b b: Int) -> Buf { o }; init(_ b: Buf) { o = b; ob = b; u = b; fatalError() } }
struct SN: ~Copyable { let o: Buf; var s = Pt(); var ob: Buf; var c: Buf { o }; var q: Pt { get { Pt() } set { } }; var g: Pt { Pt() }; var rw: Pt { _read { yield s } _modify { yield &s } }; var rd: Pt { _read { yield s } }; var ws: Pt = Pt() { didSet { } }; var os: Pt? = nil; var oo: Buf? = nil; var oc: Buf? { nil }; var oq: Pt? { get { nil } set { } }; var t = (Pt(), 1); var ar: [Pt] = []; unowned(unsafe) var u: Buf; var nc: NP; subscript(i: Int) -> Pt { get { Pt() } set { } }; subscript(b b: Int) -> Buf { o }; init(_ b: Buf) { o = b; ob = b; u = b; nc = NP() } }
final class CF { let o: Buf; var s = Pt(); var ob: Buf; var c: Buf { o }; var q: Pt { get { Pt() } set { } }; var g: Pt { Pt() }; var rw: Pt { _read { yield s } _modify { yield &s } }; var rd: Pt { _read { yield s } }; var ws: Pt = Pt() { didSet { } }; var os: Pt? = nil; var oo: Buf? = nil; var oc: Buf? { nil }; var oq: Pt? { get { nil } set { } }; var t = (Pt(), 1); var ar: [Pt] = []; unowned(unsafe) var u: Buf; var nc: NP; subscript(i: Int) -> Pt { get { Pt() } set { } }; subscript(b b: Int) -> Buf { o }; init(_ b: Buf) { o = b; ob = b; u = b; nc = NP() } }
class CO { let o: Buf; var s = Pt(); var ob: Buf; var c: Buf { o }; var q: Pt { get { Pt() } set { } }; var g: Pt { Pt() }; var rw: Pt { _read { yield s } _modify { yield &s } }; var rd: Pt { _read { yield s } }; var ws: Pt = Pt() { didSet { } }; var os: Pt? = nil; var oo: Buf? = nil; var oc: Buf? { nil }; var oq: Pt? { get { nil } set { } }; var t = (Pt(), 1); var ar: [Pt] = []; unowned(unsafe) var u: Buf; var nc: NP; subscript(i: Int) -> Pt { get { Pt() } set { } }; subscript(b b: Int) -> Buf { o }; init(_ b: Buf) { o = b; ob = b; u = b; nc = NP() } }
protocol PR { var s: Pt { get set }; var o: Buf { get }; var os: Pt? { get set }; var g: Pt { get }; var nc: NP { get set } ; subscript(i: Int) -> Pt { get set } }
protocol PC: AnyObject { var s: Pt { get set }; var o: Buf { get }; var os: Pt? { get set }; var g: Pt { get }; subscript(i: Int) -> Pt { get set } }
nonisolated(unsafe) var gc = SC(Buf()); nonisolated(unsafe) var gn = SN(Buf()); nonisolated(unsafe) var gk = CF(Buf())
struct HO: ~Copyable { var sn: SN; var sc: SC; let cf: CF; var gsn: SN { _read { yield sn } _modify { yield &sn } }; var bsn: SN { _read { yield sn } } }
final class HC { var sn: SN; var sc: SC; var cf: CF; init(_ a: consuming SN, _ b: SC, _ c: CF) { sn = a; sc = b; cf = c } }
func ptc_14_i(_ p: UnsafeMutablePointer<SC>) { p[1].oq?.a.append(1) }
func hsn_2_wm(_ p: inout HO) { p.sn.ob.m = 2 }
func hcf_10_w(_ p: borrowing HO) { p.cf.os!.x = 1 }
func opc_10_wa(_ p: CF?) { p?.os!.a = [] }
func hcf_15_w(_ p: borrowing HO) { p.cf.t.0.x = 1 }
func dic_11_w(_ p: inout [Int: SC]) { p[0]?.oo?.x = 1 }
func csn_0_r(_ p: consuming SN) { use(p.o.x) }
func co_12_mu(_ p: CO) { p.oo!.mu() }
func kc_15_ix(_ p: HC) { p.sc.t.0.a[0] += 1 }
func gt_19_re<T: PR>(_ p: inout T) { _ = p[1].re() }
func gn_16_cp() { let z = gn.ar[0]; use(z.x) }
func kc_3_r(_ p: HC) { use(p.sc.c.x) }
func ptr_2_wa(_ p: UnsafeMutablePointer<SN>) { p.pointee.ob.a = [] }
func kf_7_re(_ p: HC) { _ = p.cf.rd.re() }
func kf_2_as(_ p: HC) { p.cf.ob = p.cf.ob }
func opf_10_i(_ p: inout SC?) { p!.os!.a.append(1) }
func kf_11_r(_ p: HC) { _ = p.cf.oo?.x }
func kc_9_re(_ p: HC) { _ = p.sc.os?.re() }
func isn_11_i(_ p: inout SN) { p.oo?.a.append(1) }
func hsn_6_r(_ p: inout HO) { use(p.sn.rw.x) }
func kn_13_mu(_ p: HC) { p.sn.oc?.mu() }
func kf_3_mu(_ p: HC) { p.cf.c.mu() }
func hsn_10_ix(_ p: inout HO) { p.sn.os!.a[0] += 1 }
func hsn_15_re(_ p: inout HO) { _ = p.sn.t.0.re() }
func co_2_c(_ p: CO) { p.ob.x += 1 }
func gc_15_io() { io(&gc.t.0.x) }
func csn_13_cm(_ p: consuming SN) { p.oc?.m += 1 }
func dic_8_c(_ p: inout [Int: SC]) { p[0]?.ws.x += 1 }
func hsc_16_cm(_ p: inout HO) { p.sc.ar[0].m += 1 }
func hcf_8_mu(_ p: borrowing HO) { p.cf.ws.mu() }
func gk_17_io() { io(&gk.u.x) }
func hcf_8_ix(_ p: borrowing HO) { p.cf.ws.a[0] += 1 }
func isc_15_re(_ p: inout SC) { _ = p.t.0.re() }
func cf_11_c(_ p: CF) { p.oo?.x += 1 }
func ark_11_wa(_ p: [CF]) { p[0].oo?.a = [] }
func ark_9_i(_ p: [CF]) { p[0].os?.a.append(1) }
func bsc_11_ix(_ p: SC) { p.oo?.a[0] += 1 }
func opc_18_i(_ p: CF?) { p?.nc.a.append(1) }
func isn_18_r(_ p: inout SN) { use(p.nc.x) }
func opf_20_ix(_ p: inout SC?) { p![b: 1].a[0] += 1 }
func hbs_20_mu(_ p: borrowing HO) { p.sn[b: 1].mu() }
func opt_3_wm(_ p: inout SC?) { p?.c.m = 2 }
func kf_16_mu(_ p: HC) { p.cf.ar[0].mu() }
func ptc_6_w(_ p: UnsafeMutablePointer<SC>) { p[1].rw.x = 1 }
func kc_19_as(_ p: HC) { p.sc[1] = p.sc[1] }
func kc_19_re(_ p: HC) { _ = p.sc[1].re() }
func gc_1_ix() { gc.s.a[0] += 1 }
func opt_15_cm(_ p: inout SC?) { p?.t.0.m += 1 }
func ark_16_c(_ p: [CF]) { p[0].ar[0].x += 1 }
func ark_9_cm(_ p: [CF]) { p[0].os?.m += 1 }
func kc_8_cm(_ p: HC) { p.sc.ws.m += 1 }
func gc_12_wa() { gc.oo!.a = [] }
func cf_2_wa(_ p: CF) { p.ob.a = [] }
func hsc_19_c(_ p: inout HO) { p.sc[1].x += 1 }
func cf_4_as(_ p: CF) { p.q = p.q }
func isn_2_mu(_ p: inout SN) { p.ob.mu() }
func csn_6_r(_ p: consuming SN) { use(p.rw.x) }
func kc_11_il(_ p: HC) { if let z = p.sc.oo?.x { use(z) } }
func isn_16_c(_ p: inout SN) { p.ar[0].x += 1 }
func gt_1_c<T: PR>(_ p: inout T) { p.s.x += 1 }
func hgn_9_ix(_ p: inout HO) { p.gsn.os?.a[0] += 1 }
func cf_3_w(_ p: CF) { p.c.x = 1 }
func ptr_0_wm(_ p: UnsafeMutablePointer<SN>) { p.pointee.o.m = 2 }
func gc_2_c() { gc.ob.x += 1 }
func csn_18_ix(_ p: consuming SN) { p.nc.a[0] += 1 }
func isn_4_i(_ p: inout SN) { p.q.a.append(1) }
func opc_11_cm(_ p: CF?) { p?.oo?.m += 1 }
func isc_8_io(_ p: inout SC) { io(&p.ws.x) }
func isn_0_mu(_ p: inout SN) { p.o.mu() }
func ptr_8_mu(_ p: UnsafeMutablePointer<SN>) { p.pointee.ws.mu() }
func hbn_18_cp(_ p: borrowing HO) { let z = p.bsn.nc; use(z.x) }
func hbn_0_cm(_ p: borrowing HO) { p.bsn.o.m += 1 }
func csn_4_ix(_ p: consuming SN) { p.q.a[0] += 1 }
func ark_1_i(_ p: [CF]) { p[0].s.a.append(1) }
func csn_3_cm(_ p: consuming SN) { p.c.m += 1 }
func isc_8_mu(_ p: inout SC) { p.ws.mu() }
func kn_14_r(_ p: HC) { _ = p.sn.oq?.x }
func gk_13_mu() { gk.oc?.mu() }
func isc_0_wa(_ p: inout SC) { p.o.a = [] }
func hgn_5_r(_ p: inout HO) { use(p.gsn.g.x) }
func gk_11_wa() { gk.oo?.a = [] }
func co_8_cp(_ p: CO) { let z = p.ws; use(z.x) }
func gc_16_wa() { gc.ar[0].a = [] }
func hbn_15_r(_ p: borrowing HO) { use(p.bsn.t.0.x) }
func ptr_9_il(_ p: UnsafeMutablePointer<SN>) { if let z = p.pointee.os?.x { use(z) } }
func hcf_4_ix(_ p: borrowing HO) { p.cf.q.a[0] += 1 }
func gc_17_i() { gc.u.a.append(1) }
func gk_4_wa() { gk.q.a = [] }
func dic_2_i(_ p: inout [Int: SC]) { p[0]?.ob.a.append(1) }
func gk_1_wm() { gk.s.m = 2 }
func bsc_17_io(_ p: SC) { io(&p.u.x) }
func isn_19_cm(_ p: inout SN) { p[1].m += 1 }
func hcf_15_mu(_ p: borrowing HO) { p.cf.t.0.mu() }
func co_19_cm(_ p: CO) { p[1].m += 1 }
func isn_17_io(_ p: inout SN) { io(&p.u.x) }
func opc_19_il(_ p: CF?) { if let z = p?[1].x { use(z) } }
func ptc_15_r(_ p: UnsafeMutablePointer<SC>) { use(p[1].t.0.x) }
func ex_10_as(_ p: any PC) { p.os! = p.os! }
func hgn_1_wa(_ p: inout HO) { p.gsn.s.a = [] }
func csn_15_wm(_ p: consuming SN) { p.t.0.m = 2 }
func hcf_20_wa(_ p: borrowing HO) { p.cf[b: 1].a = [] }
func cf_16_cm(_ p: CF) { p.ar[0].m += 1 }
func cf_16_wa(_ p: CF) { p.ar[0].a = [] }
func hbs_3_w(_ p: borrowing HO) { p.sn.c.x = 1 }
func opc_18_w(_ p: CF?) { p?.nc.x = 1 }
func kf_8_c(_ p: HC) { p.cf.ws.x += 1 }
func arr_8_cm(_ p: inout [SC]) { p[0].ws.m += 1 }
func ptc_19_w(_ p: UnsafeMutablePointer<SC>) { p[1][1].x = 1 }
func co_9_ix(_ p: CO) { p.os?.a[0] += 1 }
func hcf_15_wm(_ p: borrowing HO) { p.cf.t.0.m = 2 }
func kc_15_r(_ p: HC) { use(p.sc.t.0.x) }
func hsn_10_c(_ p: inout HO) { p.sn.os!.x += 1 }
func gk_10_re() { _ = gk.os!.re() }
func ptr_0_c(_ p: UnsafeMutablePointer<SN>) { p.pointee.o.x += 1 }
func hbn_5_r(_ p: borrowing HO) { use(p.bsn.g.x) }
func isc_14_ix(_ p: inout SC) { p.oq?.a[0] += 1 }
func arr_4_as(_ p: inout [SC]) { p[0].q = p[0].q }
func gn_15_i() { gn.t.0.a.append(1) }
func bsn_20_cp(_ p: borrowing SN) { let z = p[b: 1]; use(z.x) }
func gt_19_wm<T: PR>(_ p: inout T) { p[1].m = 2 }
func kf_6_re(_ p: HC) { _ = p.cf.rw.re() }
func ark_3_wm(_ p: [CF]) { p[0].c.m = 2 }
func bsc_7_r(_ p: SC) { use(p.rd.x) }
func ptr_1_re(_ p: UnsafeMutablePointer<SN>) { _ = p.pointee.s.re() }
func bsc_10_r(_ p: SC) { use(p.os!.x) }
func ptc_15_wm(_ p: UnsafeMutablePointer<SC>) { p[1].t.0.m = 2 }
func hcf_19_i(_ p: borrowing HO) { p.cf[1].a.append(1) }
func ptc_0_wa(_ p: UnsafeMutablePointer<SC>) { p[1].o.a = [] }
func co_12_wm(_ p: CO) { p.oo!.m = 2 }
func opc_8_r(_ p: CF?) { _ = p?.ws.x }
func hsn_1_as(_ p: inout HO) { p.sn.s = p.sn.s }
func arr_0_w(_ p: inout [SC]) { p[0].o.x = 1 }
func hgn_3_cm(_ p: inout HO) { p.gsn.c.m += 1 }
func hsc_8_cp(_ p: inout HO) { let z = p.sc.ws; use(z.x) }
func co_11_w(_ p: CO) { p.oo?.x = 1 }
func kn_20_re(_ p: HC) { _ = p.sn[b: 1].re() }
func kc_0_c(_ p: HC) { p.sc.o.x += 1 }
func kn_16_c(_ p: HC) { p.sn.ar[0].x += 1 }
func hsn_6_io(_ p: inout HO) { io(&p.sn.rw.x) }
func co_19_ix(_ p: CO) { p[1].a[0] += 1 }
func hbs_12_cm(_ p: borrowing HO) { p.sn.oo!.m += 1 }
func kf_3_ix(_ p: HC) { p.cf.c.a[0] += 1 }
func arr_1_re(_ p: inout [SC]) { _ = p[0].s.re() }
func opc_1_i(_ p: CF?) { p?.s.a.append(1) }
func gc_19_cm() { gc[1].m += 1 }
func bsn_3_wa(_ p: borrowing SN) { p.c.a = [] }
func cf_10_r(_ p: CF) { use(p.os!.x) }
func opc_16_re(_ p: CF?) { _ = p?.ar[0].re() }
func gcl_9_wa<T: PC>(_ p: T) { p.os?.a = [] }
func kc_8_wa(_ p: HC) { p.sc.ws.a = [] }
func co_2_cm(_ p: CO) { p.ob.m += 1 }
func gb_5_r<T: PR>(_ p: T) { use(p.g.x) }
func bsc_11_r(_ p: SC) { _ = p.oo?.x }
func dic_6_mu(_ p: inout [Int: SC]) { p[0]?.rw.mu() }
func gcl_9_c<T: PC>(_ p: T) { p.os?.x += 1 }
func csn_2_io(_ p: consuming SN) { io(&p.ob.x) }
func gn_12_cm() { gn.oo!.m += 1 }
func hsc_13_c(_ p: inout HO) { p.sc.oc?.x += 1 }
func ptr_6_mu(_ p: UnsafeMutablePointer<SN>) { p.pointee.rw.mu() }
func isn_9_re(_ p: inout SN) { _ = p.os?.re() }
func kf_11_re(_ p: HC) { _ = p.cf.oo?.re() }
func ptr_8_r(_ p: UnsafeMutablePointer<SN>) { use(p.pointee.ws.x) }
func ark_10_w(_ p: [CF]) { p[0].os!.x = 1 }
func gk_15_r() { use(gk.t.0.x) }
func kc_4_ix(_ p: HC) { p.sc.q.a[0] += 1 }
func gn_0_c() { gn.o.x += 1 }
func ex_0_wm(_ p: any PC) { p.o.m = 2 }
func ptr_10_mu(_ p: UnsafeMutablePointer<SN>) { p.pointee.os!.mu() }
func gcl_10_cm<T: PC>(_ p: T) { p.os!.m += 1 }
func gn_20_wa() { gn[b: 1].a = [] }
func csn_12_wa(_ p: consuming SN) { p.oo!.a = [] }
func ptr_2_w(_ p: UnsafeMutablePointer<SN>) { p.pointee.ob.x = 1 }
func gcl_0_r<T: PC>(_ p: T) { use(p.o.x) }
func ptc_17_re(_ p: UnsafeMutablePointer<SC>) { _ = p[1].u.re() }
func kf_17_as(_ p: HC) { p.cf.u = p.cf.u }
func hcf_11_w(_ p: borrowing HO) { p.cf.oo?.x = 1 }
func gk_1_mu() { gk.s.mu() }
func hgn_2_r(_ p: inout HO) { use(p.gsn.ob.x) }
func arr_12_cp(_ p: inout [SC]) { let z = p[0].oo!; use(z.x) }
func arr_16_wa(_ p: inout [SC]) { p[0].ar[0].a = [] }
func arr_6_re(_ p: inout [SC]) { _ = p[0].rw.re() }
func bsc_0_i(_ p: SC) { p.o.a.append(1) }
func hsc_6_cm(_ p: inout HO) { p.sc.rw.m += 1 }
func kc_4_as(_ p: HC) { p.sc.q = p.sc.q }
func hbn_12_wa(_ p: borrowing HO) { p.bsn.oo!.a = [] }
func hbs_7_cp(_ p: borrowing HO) { let z = p.sn.rd; use(z.x) }
func gcl_1_cp<T: PC>(_ p: T) { let z = p.s; use(z.x) }
func kf_0_i(_ p: HC) { p.cf.o.a.append(1) }
func isn_14_w(_ p: inout SN) { p.oq?.x = 1 }
func ark_9_re(_ p: [CF]) { _ = p[0].os?.re() }
func opf_13_r(_ p: inout SC?) { _ = p!.oc?.x }
func ptr_12_cm(_ p: UnsafeMutablePointer<SN>) { p.pointee.oo!.m += 1 }
func dic_6_wm(_ p: inout [Int: SC]) { p[0]?.rw.m = 2 }
func kc_2_wa(_ p: HC) { p.sc.ob.a = [] }
func gn_8_cp() { let z = gn.ws; use(z.x) }
func hsn_9_wa(_ p: inout HO) { p.sn.os?.a = [] }
func opf_11_c(_ p: inout SC?) { p!.oo?.x += 1 }
func ptr_19_wm(_ p: UnsafeMutablePointer<SN>) { p.pointee[1].m = 2 }
func kf_15_io(_ p: HC) { io(&p.cf.t.0.x) }
func isc_13_ix(_ p: inout SC) { p.oc?.a[0] += 1 }
func hbs_2_cp(_ p: borrowing HO) { let z = p.sn.ob; use(z.x) }
func isn_1_re(_ p: inout SN) { _ = p.s.re() }
func kn_6_io(_ p: HC) { io(&p.sn.rw.x) }
func kn_12_ix(_ p: HC) { p.sn.oo!.a[0] += 1 }
func bsn_17_re(_ p: borrowing SN) { _ = p.u.re() }
func ptc_11_re(_ p: UnsafeMutablePointer<SC>) { _ = p[1].oo?.re() }
func isn_19_i(_ p: inout SN) { p[1].a.append(1) }
func ark_12_ix(_ p: [CF]) { p[0].oo!.a[0] += 1 }
func co_13_i(_ p: CO) { p.oc?.a.append(1) }
func hsc_4_cp(_ p: inout HO) { let z = p.sc.q; use(z.x) }
func hsc_17_as(_ p: inout HO) { p.sc.u = p.sc.u }
func kn_11_i(_ p: HC) { p.sn.oo?.a.append(1) }
func hsc_1_c(_ p: inout HO) { p.sc.s.x += 1 }
func hbs_12_cp(_ p: borrowing HO) { let z = p.sn.oo!; use(z.x) }
func kf_3_r(_ p: HC) { use(p.cf.c.x) }
func hsn_3_re(_ p: inout HO) { _ = p.sn.c.re() }
func gc_13_wm() { gc.oc?.m = 2 }
func co_20_cm(_ p: CO) { p[b: 1].m += 1 }
func hsn_19_wa(_ p: inout HO) { p.sn[1].a = [] }
func co_17_i(_ p: CO) { p.u.a.append(1) }
func isc_12_io(_ p: inout SC) { io(&p.oo!.x) }
func ark_4_i(_ p: [CF]) { p[0].q.a.append(1) }
func ark_6_mu(_ p: [CF]) { p[0].rw.mu() }
func kc_1_cm(_ p: HC) { p.sc.s.m += 1 }
func ptr_13_wm(_ p: UnsafeMutablePointer<SN>) { p.pointee.oc?.m = 2 }
func hsn_18_wm(_ p: inout HO) { p.sn.nc.m = 2 }
func cf_15_c(_ p: CF) { p.t.0.x += 1 }
func dic_14_re(_ p: inout [Int: SC]) { _ = p[0]?.oq?.re() }
func gb_1_r<T: PR>(_ p: T) { use(p.s.x) }
func co_11_i(_ p: CO) { p.oo?.a.append(1) }
func opc_5_re(_ p: CF?) { _ = p?.g.re() }
func gn_12_c() { gn.oo!.x += 1 }
func opc_17_i(_ p: CF?) { p?.u.a.append(1) }
func hcf_11_cm(_ p: borrowing HO) { p.cf.oo?.m += 1 }
func ark_17_wa(_ p: [CF]) { p[0].u.a = [] }
func ptc_1_i(_ p: UnsafeMutablePointer<SC>) { p[1].s.a.append(1) }
func hsn_18_wa(_ p: inout HO) { p.sn.nc.a = [] }
func co_10_as(_ p: CO) { p.os! = p.os! }
func gc_19_mu() { gc[1].mu() }
func gcl_0_w<T: PC>(_ p: T) { p.o.x = 1 }
func csn_17_r(_ p: consuming SN) { use(p.u.x) }
func isn_15_wm(_ p: inout SN) { p.t.0.m = 2 }
func gk_11_re() { _ = gk.oo?.re() }
func opc_5_r(_ p: CF?) { _ = p?.g.x }
func hgn_2_c(_ p: inout HO) { p.gsn.ob.x += 1 }
func ptr_20_mu(_ p: UnsafeMutablePointer<SN>) { p.pointee[b: 1].mu() }
func ark_4_mu(_ p: [CF]) { p[0].q.mu() }
func ex_19_ix(_ p: any PC) { p[1].a[0] += 1 }
func hgn_15_io(_ p: inout HO) { io(&p.gsn.t.0.x) }
func isc_3_io(_ p: inout SC) { io(&p.c.x) }
func kc_19_mu(_ p: HC) { p.sc[1].mu() }
func opc_12_wa(_ p: CF?) { p?.oo!.a = [] }
func isn_8_i(_ p: inout SN) { p.ws.a.append(1) }
func hbs_5_r(_ p: borrowing HO) { use(p.sn.g.x) }
func ptc_6_mu(_ p: UnsafeMutablePointer<SC>) { p[1].rw.mu() }
func hsn_17_io(_ p: inout HO) { io(&p.sn.u.x) }
func ptr_16_r(_ p: UnsafeMutablePointer<SN>) { use(p.pointee.ar[0].x) }
func dic_11_r(_ p: inout [Int: SC]) { _ = p[0]?.oo?.x }
func hsc_16_w(_ p: inout HO) { p.sc.ar[0].x = 1 }
func hbs_11_wm(_ p: borrowing HO) { p.sn.oo?.m = 2 }
func ex_1_cp(_ p: any PC) { let z = p.s; use(z.x) }
func gc_12_cm() { gc.oo!.m += 1 }
func csn_0_wm(_ p: consuming SN) { p.o.m = 2 }
func dic_4_il(_ p: inout [Int: SC]) { if let z = p[0]?.q.x { use(z) } }
func kf_20_cm(_ p: HC) { p.cf[b: 1].m += 1 }
func kn_0_i(_ p: HC) { p.sn.o.a.append(1) }
func csn_7_re(_ p: consuming SN) { _ = p.rd.re() }
func opf_12_i(_ p: inout SC?) { p!.oo!.a.append(1) }
func bsc_0_wa(_ p: SC) { p.o.a = [] }
func gn_14_cm() { gn.oq?.m += 1 }
func csn_4_wa(_ p: consuming SN) { p.q.a = [] }
func hbn_20_wa(_ p: borrowing HO) { p.bsn[b: 1].a = [] }
func arr_9_il(_ p: inout [SC]) { if let z = p[0].os?.x { use(z) } }
func kf_19_r(_ p: HC) { use(p.cf[1].x) }
func kf_15_c(_ p: HC) { p.cf.t.0.x += 1 }
func hcf_6_cm(_ p: borrowing HO) { p.cf.rw.m += 1 }
func gn_1_ix() { gn.s.a[0] += 1 }
func arr_6_c(_ p: inout [SC]) { p[0].rw.x += 1 }
func ptr_12_r(_ p: UnsafeMutablePointer<SN>) { use(p.pointee.oo!.x) }
func hsc_11_il(_ p: inout HO) { if let z = p.sc.oo?.x { use(z) } }
func ptr_10_c(_ p: UnsafeMutablePointer<SN>) { p.pointee.os!.x += 1 }
func gn_17_wm() { gn.u.m = 2 }
func hbn_2_w(_ p: borrowing HO) { p.bsn.ob.x = 1 }
func kf_6_ix(_ p: HC) { p.cf.rw.a[0] += 1 }
func gt_9_wa<T: PR>(_ p: inout T) { p.os?.a = [] }
func hsn_3_cm(_ p: inout HO) { p.sn.c.m += 1 }
func kf_0_ix(_ p: HC) { p.cf.o.a[0] += 1 }
func hsn_0_wa(_ p: inout HO) { p.sn.o.a = [] }
func hgn_8_cm(_ p: inout HO) { p.gsn.ws.m += 1 }
func kn_14_mu(_ p: HC) { p.sn.oq?.mu() }
func ptr_3_io(_ p: UnsafeMutablePointer<SN>) { io(&p.pointee.c.x) }
func isn_10_re(_ p: inout SN) { _ = p.os!.re() }
func bsc_0_wm(_ p: SC) { p.o.m = 2 }
func gc_13_il() { if let z = gc.oc?.x { use(z) } }
func kc_6_wm(_ p: HC) { p.sc.rw.m = 2 }
func ptc_3_wm(_ p: UnsafeMutablePointer<SC>) { p[1].c.m = 2 }
func gcl_0_i<T: PC>(_ p: T) { p.o.a.append(1) }
func hgn_13_ix(_ p: inout HO) { p.gsn.oc?.a[0] += 1 }
func hcf_1_i(_ p: borrowing HO) { p.cf.s.a.append(1) }
func kc_0_wm(_ p: HC) { p.sc.o.m = 2 }
func kc_0_mu(_ p: HC) { p.sc.o.mu() }
func kf_19_io(_ p: HC) { io(&p.cf[1].x) }
func gc_19_wa() { gc[1].a = [] }
func kf_14_wm(_ p: HC) { p.cf.oq?.m = 2 }
func hbs_13_wa(_ p: borrowing HO) { p.sn.oc?.a = [] }
func opc_6_il(_ p: CF?) { if let z = p?.rw.x { use(z) } }
func hsc_1_mu(_ p: inout HO) { p.sc.s.mu() }
func gt_1_r<T: PR>(_ p: inout T) { use(p.s.x) }
func cf_16_w(_ p: CF) { p.ar[0].x = 1 }
func hsc_19_ix(_ p: inout HO) { p.sc[1].a[0] += 1 }
func hsn_9_ix(_ p: inout HO) { p.sn.os?.a[0] += 1 }
func gk_15_i() { gk.t.0.a.append(1) }
func isn_17_wa(_ p: inout SN) { p.u.a = [] }
func csn_17_cm(_ p: consuming SN) { p.u.m += 1 }
func hbs_16_cp(_ p: borrowing HO) { let z = p.sn.ar[0]; use(z.x) }
func opf_11_cm(_ p: inout SC?) { p!.oo?.m += 1 }
func hbn_17_wa(_ p: borrowing HO) { p.bsn.u.a = [] }
func dic_9_ix(_ p: inout [Int: SC]) { p[0]?.os?.a[0] += 1 }
func hbs_4_re(_ p: borrowing HO) { _ = p.sn.q.re() }
func arr_20_mu(_ p: inout [SC]) { p[0][b: 1].mu() }
func kc_6_c(_ p: HC) { p.sc.rw.x += 1 }
func ark_2_cp(_ p: [CF]) { let z = p[0].ob; use(z.x) }
func dic_16_re(_ p: inout [Int: SC]) { _ = p[0]?.ar[0].re() }
func hsn_20_wm(_ p: inout HO) { p.sn[b: 1].m = 2 }
func ptc_6_c(_ p: UnsafeMutablePointer<SC>) { p[1].rw.x += 1 }
func kn_9_ix(_ p: HC) { p.sn.os?.a[0] += 1 }
func ptr_8_i(_ p: UnsafeMutablePointer<SN>) { p.pointee.ws.a.append(1) }
func opf_17_re(_ p: inout SC?) { _ = p!.u.re() }
func gn_2_cm() { gn.ob.m += 1 }
func gn_15_re() { _ = gn.t.0.re() }
func arr_14_wa(_ p: inout [SC]) { p[0].oq?.a = [] }
func hgn_17_c(_ p: inout HO) { p.gsn.u.x += 1 }
func gn_0_re() { _ = gn.o.re() }
func gn_11_w() { gn.oo?.x = 1 }
func ark_0_i(_ p: [CF]) { p[0].o.a.append(1) }
func cf_1_cm(_ p: CF) { p.s.m += 1 }
func gk_14_w() { gk.oq?.x = 1 }
func isc_6_i(_ p: inout SC) { p.rw.a.append(1) }
func ark_4_as(_ p: [CF]) { p[0].q = p[0].q }
func kf_16_ix(_ p: HC) { p.cf.ar[0].a[0] += 1 }
func ptr_7_r(_ p: UnsafeMutablePointer<SN>) { use(p.pointee.rd.x) }
func co_18_w(_ p: CO) { p.nc.x = 1 }
func opt_10_w(_ p: inout SC?) { p?.os!.x = 1 }
func kn_4_cp(_ p: HC) { let z = p.sn.q; use(z.x) }
func isc_10_cm(_ p: inout SC) { p.os!.m += 1 }
func kn_2_wa(_ p: HC) { p.sn.ob.a = [] }
func csn_1_wa(_ p: consuming SN) { p.s.a = [] }
func hcf_4_wm(_ p: borrowing HO) { p.cf.q.m = 2 }
func hcf_2_ix(_ p: borrowing HO) { p.cf.ob.a[0] += 1 }
func bsn_7_cp(_ p: borrowing SN) { let z = p.rd; use(z.x) }
func csn_8_wa(_ p: consuming SN) { p.ws.a = [] }
func bsn_11_i(_ p: borrowing SN) { p.oo?.a.append(1) }
func ptr_15_wa(_ p: UnsafeMutablePointer<SN>) { p.pointee.t.0.a = [] }
func opc_19_r(_ p: CF?) { _ = p?[1].x }
func csn_1_wm(_ p: consuming SN) { p.s.m = 2 }
func isn_16_re(_ p: inout SN) { _ = p.ar[0].re() }
func bsc_20_mu(_ p: SC) { p[b: 1].mu() }
func kf_3_wm(_ p: HC) { p.cf.c.m = 2 }
func hbs_0_i(_ p: borrowing HO) { p.sn.o.a.append(1) }
func ptc_16_w(_ p: UnsafeMutablePointer<SC>) { p[1].ar[0].x = 1 }
func hbs_3_i(_ p: borrowing HO) { p.sn.c.a.append(1) }
func csn_8_re(_ p: consuming SN) { _ = p.ws.re() }
func gt_9_wm<T: PR>(_ p: inout T) { p.os?.m = 2 }
func gc_3_i() { gc.c.a.append(1) }
func kf_2_cm(_ p: HC) { p.cf.ob.m += 1 }
func opt_11_ix(_ p: inout SC?) { p?.oo?.a[0] += 1 }
func gt_9_cm<T: PR>(_ p: inout T) { p.os?.m += 1 }
func bsn_3_mu(_ p: borrowing SN) { p.c.mu() }
func kn_13_re(_ p: HC) { _ = p.sn.oc?.re() }
func hsc_6_ix(_ p: inout HO) { p.sc.rw.a[0] += 1 }
func bsn_6_r(_ p: borrowing SN) { use(p.rw.x) }
func ptc_9_wa(_ p: UnsafeMutablePointer<SC>) { p[1].os?.a = [] }
func opc_14_il(_ p: CF?) { if let z = p?.oq?.x { use(z) } }
func hbs_3_ix(_ p: borrowing HO) { p.sn.c.a[0] += 1 }
func cf_16_i(_ p: CF) { p.ar[0].a.append(1) }
func gn_19_w() { gn[1].x = 1 }
func co_1_re(_ p: CO) { _ = p.s.re() }
func dic_6_cm(_ p: inout [Int: SC]) { p[0]?.rw.m += 1 }
func hcf_1_re(_ p: borrowing HO) { _ = p.cf.s.re() }
func ex_10_i(_ p: any PC) { p.os!.a.append(1) }
func hsn_6_mu(_ p: inout HO) { p.sn.rw.mu() }
func bsc_13_mu(_ p: SC) { p.oc?.mu() }
func ptr_6_re(_ p: UnsafeMutablePointer<SN>) { _ = p.pointee.rw.re() }
func ptr_18_re(_ p: UnsafeMutablePointer<SN>) { _ = p.pointee.nc.re() }
func hbs_3_cm(_ p: borrowing HO) { p.sn.c.m += 1 }
func ptr_2_re(_ p: UnsafeMutablePointer<SN>) { _ = p.pointee.ob.re() }
func gn_3_cm() { gn.c.m += 1 }
func hgn_19_cp(_ p: inout HO) { let z = p.gsn[1]; use(z.x) }
func hcf_0_mu(_ p: borrowing HO) { p.cf.o.mu() }
func ptr_10_i(_ p: UnsafeMutablePointer<SN>) { p.pointee.os!.a.append(1) }
func opc_14_i(_ p: CF?) { p?.oq?.a.append(1) }
func isc_6_ix(_ p: inout SC) { p.rw.a[0] += 1 }
func csn_4_w(_ p: consuming SN) { p.q.x = 1 }
func ptc_4_c(_ p: UnsafeMutablePointer<SC>) { p[1].q.x += 1 }
func co_9_il(_ p: CO) { if let z = p.os?.x { use(z) } }
func arr_15_cm(_ p: inout [SC]) { p[0].t.0.m += 1 }
func dic_0_re(_ p: inout [Int: SC]) { _ = p[0]?.o.re() }
func kn_16_cm(_ p: HC) { p.sn.ar[0].m += 1 }
func gc_11_ix() { gc.oo?.a[0] += 1 }
func dic_20_ix(_ p: inout [Int: SC]) { p[0]?[b: 1].a[0] += 1 }
func hsc_1_io(_ p: inout HO) { io(&p.sc.s.x) }
func hgn_8_c(_ p: inout HO) { p.gsn.ws.x += 1 }
func hsn_20_mu(_ p: inout HO) { p.sn[b: 1].mu() }
func gc_14_r() { _ = gc.oq?.x }
func opt_3_w(_ p: inout SC?) { p?.c.x = 1 }
func kc_8_wm(_ p: HC) { p.sc.ws.m = 2 }
func kc_1_wa(_ p: HC) { p.sc.s.a = [] }
func hcf_20_io(_ p: borrowing HO) { io(&p.cf[b: 1].x) }
func hsc_4_cm(_ p: inout HO) { p.sc.q.m += 1 }
func isc_11_ix(_ p: inout SC) { p.oo?.a[0] += 1 }
func bsn_20_ix(_ p: borrowing SN) { p[b: 1].a[0] += 1 }
func opf_7_re(_ p: inout SC?) { _ = p!.rd.re() }
func gk_12_r() { use(gk.oo!.x) }
func kn_3_w(_ p: HC) { p.sn.c.x = 1 }
func kn_3_wa(_ p: HC) { p.sn.c.a = [] }
func opc_20_mu(_ p: CF?) { p?[b: 1].mu() }
func ex_9_ix(_ p: any PC) { p.os?.a[0] += 1 }
func arr_19_i(_ p: inout [SC]) { p[0][1].a.append(1) }
func arr_15_re(_ p: inout [SC]) { _ = p[0].t.0.re() }
func hsc_8_ix(_ p: inout HO) { p.sc.ws.a[0] += 1 }
func gc_8_cm() { gc.ws.m += 1 }
func csn_16_io(_ p: consuming SN) { io(&p.ar[0].x) }
func gc_1_mu() { gc.s.mu() }
func cf_2_io(_ p: CF) { io(&p.ob.x) }
func isc_12_cp(_ p: inout SC) { let z = p.oo!; use(z.x) }
func hcf_16_i(_ p: borrowing HO) { p.cf.ar[0].a.append(1) }
func co_15_wa(_ p: CO) { p.t.0.a = [] }
func hsn_0_c(_ p: inout HO) { p.sn.o.x += 1 }
func arr_4_i(_ p: inout [SC]) { p[0].q.a.append(1) }
func gcl_10_r<T: PC>(_ p: T) { use(p.os!.x) }
func gk_6_mu() { gk.rw.mu() }
func gk_2_i() { gk.ob.a.append(1) }
func hbn_7_r(_ p: borrowing HO) { use(p.bsn.rd.x) }
func co_15_as(_ p: CO) { p.t.0 = p.t.0 }
func kf_4_wa(_ p: HC) { p.cf.q.a = [] }
func isc_4_w(_ p: inout SC) { p.q.x = 1 }
func dic_1_r(_ p: inout [Int: SC]) { _ = p[0]?.s.x }
func opt_1_il(_ p: inout SC?) { if let z = p?.s.x { use(z) } }
func opf_2_re(_ p: inout SC?) { _ = p!.ob.re() }
func opt_2_cm(_ p: inout SC?) { p?.ob.m += 1 }
func bsn_10_r(_ p: borrowing SN) { use(p.os!.x) }
func gk_20_wa() { gk[b: 1].a = [] }
func opt_3_ix(_ p: inout SC?) { p?.c.a[0] += 1 }
func gcl_5_cp<T: PC>(_ p: T) { let z = p.g; use(z.x) }
func hsn_14_ix(_ p: inout HO) { p.sn.oq?.a[0] += 1 }
func csn_8_cp(_ p: consuming SN) { let z = p.ws; use(z.x) }
func csn_12_ix(_ p: consuming SN) { p.oo!.a[0] += 1 }
func csn_19_cm(_ p: consuming SN) { p[1].m += 1 }
func gn_9_c() { gn.os?.x += 1 }
func hsn_0_wm(_ p: inout HO) { p.sn.o.m = 2 }
func gn_16_mu() { gn.ar[0].mu() }
func gk_9_re() { _ = gk.os?.re() }
func ark_20_wm(_ p: [CF]) { p[0][b: 1].m = 2 }
func bsc_13_r(_ p: SC) { _ = p.oc?.x }
func co_12_re(_ p: CO) { _ = p.oo!.re() }
func gn_20_i() { gn[b: 1].a.append(1) }
func hgn_1_i(_ p: inout HO) { p.gsn.s.a.append(1) }
func gc_4_r() { use(gc.q.x) }
func isn_0_wa(_ p: inout SN) { p.o.a = [] }
func kf_8_wa(_ p: HC) { p.cf.ws.a = [] }
func hbn_19_cp(_ p: borrowing HO) { let z = p.bsn[1]; use(z.x) }
func opc_11_i(_ p: CF?) { p?.oo?.a.append(1) }
func gc_10_ix() { gc.os!.a[0] += 1 }
func hsc_11_cm(_ p: inout HO) { p.sc.oo?.m += 1 }
func hbn_3_re(_ p: borrowing HO) { _ = p.bsn.c.re() }
func hsc_2_cp(_ p: inout HO) { let z = p.sc.ob; use(z.x) }
func hcf_2_mu(_ p: borrowing HO) { p.cf.ob.mu() }
func hsn_11_i(_ p: inout HO) { p.sn.oo?.a.append(1) }
func opt_10_wa(_ p: inout SC?) { p?.os!.a = [] }
func kn_16_wm(_ p: HC) { p.sn.ar[0].m = 2 }
func opf_8_as(_ p: inout SC?) { p!.ws = p!.ws }
func hbn_13_c(_ p: borrowing HO) { p.bsn.oc?.x += 1 }
func ark_2_ix(_ p: [CF]) { p[0].ob.a[0] += 1 }
func kn_14_ix(_ p: HC) { p.sn.oq?.a[0] += 1 }
func gn_19_as() { gn[1] = gn[1] }
func kn_19_mu(_ p: HC) { p.sn[1].mu() }
func kf_11_i(_ p: HC) { p.cf.oo?.a.append(1) }
func kf_1_wm(_ p: HC) { p.cf.s.m = 2 }
func cf_14_c(_ p: CF) { p.oq?.x += 1 }
func opt_14_w(_ p: inout SC?) { p?.oq?.x = 1 }
func co_14_w(_ p: CO) { p.oq?.x = 1 }
func gc_6_c() { gc.rw.x += 1 }
func bsn_8_re(_ p: borrowing SN) { _ = p.ws.re() }
func dic_3_cm(_ p: inout [Int: SC]) { p[0]?.c.m += 1 }
func hgn_14_re(_ p: inout HO) { _ = p.gsn.oq?.re() }
func gc_3_wm() { gc.c.m = 2 }
func ptc_4_cp(_ p: UnsafeMutablePointer<SC>) { let z = p[1].q; use(z.x) }
func hgn_19_wa(_ p: inout HO) { p.gsn[1].a = [] }
func gk_11_w() { gk.oo?.x = 1 }
func isn_14_r(_ p: inout SN) { _ = p.oq?.x }
func hsc_20_io(_ p: inout HO) { io(&p.sc[b: 1].x) }
func isn_3_cp(_ p: inout SN) { let z = p.c; use(z.x) }
func csn_7_r(_ p: consuming SN) { use(p.rd.x) }
func kn_2_wm(_ p: HC) { p.sn.ob.m = 2 }
func opt_17_i(_ p: inout SC?) { p?.u.a.append(1) }
func hsc_19_mu(_ p: inout HO) { p.sc[1].mu() }
func ark_2_i(_ p: [CF]) { p[0].ob.a.append(1) }
func hsc_8_c(_ p: inout HO) { p.sc.ws.x += 1 }
func kn_18_r(_ p: HC) { use(p.sn.nc.x) }
func ptr_2_c(_ p: UnsafeMutablePointer<SN>) { p.pointee.ob.x += 1 }
func cf_1_wm(_ p: CF) { p.s.m = 2 }
func gc_7_re() { _ = gc.rd.re() }
func kn_15_re(_ p: HC) { _ = p.sn.t.0.re() }
func csn_5_re(_ p: consuming SN) { _ = p.g.re() }
func ptr_19_cp(_ p: UnsafeMutablePointer<SN>) { let z = p.pointee[1]; use(z.x) }
func hsn_20_re(_ p: inout HO) { _ = p.sn[b: 1].re() }
func hgn_14_wm(_ p: inout HO) { p.gsn.oq?.m = 2 }
func arr_0_wa(_ p: inout [SC]) { p[0].o.a = [] }
func hcf_3_wm(_ p: borrowing HO) { p.cf.c.m = 2 }
func hsc_1_i(_ p: inout HO) { p.sc.s.a.append(1) }
func hgn_9_wm(_ p: inout HO) { p.gsn.os?.m = 2 }
func gn_7_r() { use(gn.rd.x) }
func gb_0_cm<T: PR>(_ p: T) { p.o.m += 1 }
func ptr_2_mu(_ p: UnsafeMutablePointer<SN>) { p.pointee.ob.mu() }
func hcf_6_c(_ p: borrowing HO) { p.cf.rw.x += 1 }
func cf_6_cp(_ p: CF) { let z = p.rw; use(z.x) }
func kn_2_r(_ p: HC) { use(p.sn.ob.x) }
func opc_14_re(_ p: CF?) { _ = p?.oq?.re() }
func opc_20_i(_ p: CF?) { p?[b: 1].a.append(1) }
func ark_0_w(_ p: [CF]) { p[0].o.x = 1 }
func ptr_1_wm(_ p: UnsafeMutablePointer<SN>) { p.pointee.s.m = 2 }
func bsc_3_cm(_ p: SC) { p.c.m += 1 }
func ark_1_re(_ p: [CF]) { _ = p[0].s.re() }
func kc_14_ix(_ p: HC) { p.sc.oq?.a[0] += 1 }
func hbs_12_io(_ p: borrowing HO) { io(&p.sn.oo!.x) }
func kc_12_wa(_ p: HC) { p.sc.oo!.a = [] }
func opf_1_c(_ p: inout SC?) { p!.s.x += 1 }
func hsn_13_mu(_ p: inout HO) { p.sn.oc?.mu() }
func csn_19_as(_ p: consuming SN) { p[1] = p[1] }
func gn_4_i() { gn.q.a.append(1) }
func bsn_13_cm(_ p: borrowing SN) { p.oc?.m += 1 }
func hcf_17_re(_ p: borrowing HO) { _ = p.cf.u.re() }
func isc_20_cm(_ p: inout SC) { p[b: 1].m += 1 }
func co_15_mu(_ p: CO) { p.t.0.mu() }
func co_10_cm(_ p: CO) { p.os!.m += 1 }
func hbs_12_i(_ p: borrowing HO) { p.sn.oo!.a.append(1) }
func csn_16_wa(_ p: consuming SN) { p.ar[0].a = [] }
func ptr_13_c(_ p: UnsafeMutablePointer<SN>) { p.pointee.oc?.x += 1 }
func ark_8_re(_ p: [CF]) { _ = p[0].ws.re() }
func cf_7_r(_ p: CF) { use(p.rd.x) }
func hbn_3_i(_ p: borrowing HO) { p.bsn.c.a.append(1) }
func opf_6_ix(_ p: inout SC?) { p!.rw.a[0] += 1 }
func arr_6_mu(_ p: inout [SC]) { p[0].rw.mu() }
func isc_19_cp(_ p: inout SC) { let z = p[1]; use(z.x) }
func co_20_io(_ p: CO) { io(&p[b: 1].x) }
func co_18_cm(_ p: CO) { p.nc.m += 1 }
func ptr_11_c(_ p: UnsafeMutablePointer<SN>) { p.pointee.oo?.x += 1 }
func bsc_3_c(_ p: SC) { p.c.x += 1 }
func hbs_11_wa(_ p: borrowing HO) { p.sn.oo?.a = [] }
func isc_6_r(_ p: inout SC) { use(p.rw.x) }
func cf_17_io(_ p: CF) { io(&p.u.x) }
func hgn_4_cm(_ p: inout HO) { p.gsn.q.m += 1 }
func ptc_15_re(_ p: UnsafeMutablePointer<SC>) { _ = p[1].t.0.re() }
func kc_16_ix(_ p: HC) { p.sc.ar[0].a[0] += 1 }
func gk_11_ix() { gk.oo?.a[0] += 1 }
func hgn_8_ix(_ p: inout HO) { p.gsn.ws.a[0] += 1 }
func arr_5_re(_ p: inout [SC]) { _ = p[0].g.re() }
func gn_1_i() { gn.s.a.append(1) }
func opc_19_wm(_ p: CF?) { p?[1].m = 2 }
func opt_14_wa(_ p: inout SC?) { p?.oq?.a = [] }
func co_20_wm(_ p: CO) { p[b: 1].m = 2 }
func arr_20_re(_ p: inout [SC]) { _ = p[0][b: 1].re() }
func hcf_15_wa(_ p: borrowing HO) { p.cf.t.0.a = [] }
func hsc_10_mu(_ p: inout HO) { p.sc.os!.mu() }
func gn_14_w() { gn.oq?.x = 1 }
func arr_19_as(_ p: inout [SC]) { p[0][1] = p[0][1] }
func hsc_19_re(_ p: inout HO) { _ = p.sc[1].re() }
func bsn_3_i(_ p: borrowing SN) { p.c.a.append(1) }
func gt_18_c<T: PR>(_ p: inout T) { p.nc.x += 1 }
func gk_15_re() { _ = gk.t.0.re() }
func kf_13_wa(_ p: HC) { p.cf.oc?.a = [] }
func opf_10_r(_ p: inout SC?) { use(p!.os!.x) }
func bsc_12_cp(_ p: SC) { let z = p.oo!; use(z.x) }
func ptr_17_ix(_ p: UnsafeMutablePointer<SN>) { p.pointee.u.a[0] += 1 }
func opt_10_mu(_ p: inout SC?) { p?.os!.mu() }
func cf_15_wa(_ p: CF) { p.t.0.a = [] }
func bsc_12_r(_ p: SC) { use(p.oo!.x) }
func kn_4_cm(_ p: HC) { p.sn.q.m += 1 }
func ptc_17_cm(_ p: UnsafeMutablePointer<SC>) { p[1].u.m += 1 }
func arr_15_mu(_ p: inout [SC]) { p[0].t.0.mu() }
func co_16_r(_ p: CO) { use(p.ar[0].x) }
func kf_1_as(_ p: HC) { p.cf.s = p.cf.s }
func kf_0_wa(_ p: HC) { p.cf.o.a = [] }
func kc_20_re(_ p: HC) { _ = p.sc[b: 1].re() }
func gc_6_mu() { gc.rw.mu() }
func gn_8_re() { _ = gn.ws.re() }
func kf_4_ix(_ p: HC) { p.cf.q.a[0] += 1 }
func hgn_3_io(_ p: inout HO) { io(&p.gsn.c.x) }
func opt_17_wm(_ p: inout SC?) { p?.u.m = 2 }
func isn_8_re(_ p: inout SN) { _ = p.ws.re() }
func cf_10_io(_ p: CF) { io(&p.os!.x) }
func gc_14_wa() { gc.oq?.a = [] }
func co_9_mu(_ p: CO) { p.os?.mu() }
func dic_17_w(_ p: inout [Int: SC]) { p[0]?.u.x = 1 }
func gn_8_cm() { gn.ws.m += 1 }
func hsc_8_wa(_ p: inout HO) { p.sc.ws.a = [] }
func bsn_11_wm(_ p: borrowing SN) { p.oo?.m = 2 }
func isc_8_c(_ p: inout SC) { p.ws.x += 1 }
func ptr_8_wm(_ p: UnsafeMutablePointer<SN>) { p.pointee.ws.m = 2 }
func hcf_4_re(_ p: borrowing HO) { _ = p.cf.q.re() }
func dic_12_mu(_ p: inout [Int: SC]) { p[0]?.oo!.mu() }
func arr_6_wm(_ p: inout [SC]) { p[0].rw.m = 2 }
func dic_19_w(_ p: inout [Int: SC]) { p[0]?[1].x = 1 }
func isn_1_ix(_ p: inout SN) { p.s.a[0] += 1 }
func cf_4_w(_ p: CF) { p.q.x = 1 }
func ptc_5_re(_ p: UnsafeMutablePointer<SC>) { _ = p[1].g.re() }
func ark_10_cp(_ p: [CF]) { let z = p[0].os!; use(z.x) }
func co_18_i(_ p: CO) { p.nc.a.append(1) }
func hgn_14_il(_ p: inout HO) { if let z = p.gsn.oq?.x { use(z) } }
func co_10_w(_ p: CO) { p.os!.x = 1 }
func hgn_0_wm(_ p: inout HO) { p.gsn.o.m = 2 }
func hcf_20_cp(_ p: borrowing HO) { let z = p.cf[b: 1]; use(z.x) }
func kf_15_wm(_ p: HC) { p.cf.t.0.m = 2 }
func cf_10_wm(_ p: CF) { p.os!.m = 2 }
func arr_8_cp(_ p: inout [SC]) { let z = p[0].ws; use(z.x) }
func arr_2_ix(_ p: inout [SC]) { p[0].ob.a[0] += 1 }
func gcl_19_w<T: PC>(_ p: T) { p[1].x = 1 }
func bsc_17_wa(_ p: SC) { p.u.a = [] }
func hsc_15_mu(_ p: inout HO) { p.sc.t.0.mu() }
func kc_15_c(_ p: HC) { p.sc.t.0.x += 1 }
func opt_8_re(_ p: inout SC?) { _ = p?.ws.re() }
func ark_8_cm(_ p: [CF]) { p[0].ws.m += 1 }
func bsc_14_re(_ p: SC) { _ = p.oq?.re() }
func opc_1_w(_ p: CF?) { p?.s.x = 1 }
func isn_9_il(_ p: inout SN) { if let z = p.os?.x { use(z) } }
func csn_3_wm(_ p: consuming SN) { p.c.m = 2 }
func ptr_20_c(_ p: UnsafeMutablePointer<SN>) { p.pointee[b: 1].x += 1 }
func ptc_6_r(_ p: UnsafeMutablePointer<SC>) { use(p[1].rw.x) }
func isn_12_io(_ p: inout SN) { io(&p.oo!.x) }
func ptr_19_c(_ p: UnsafeMutablePointer<SN>) { p.pointee[1].x += 1 }
func bsc_6_cp(_ p: SC) { let z = p.rw; use(z.x) }
func opt_15_ix(_ p: inout SC?) { p?.t.0.a[0] += 1 }
func opc_17_wm(_ p: CF?) { p?.u.m = 2 }
func hsc_1_re(_ p: inout HO) { _ = p.sc.s.re() }
func hgn_5_re(_ p: inout HO) { _ = p.gsn.g.re() }
func co_4_w(_ p: CO) { p.q.x = 1 }
func ptr_13_re(_ p: UnsafeMutablePointer<SN>) { _ = p.pointee.oc?.re() }
func ex_1_w(_ p: any PC) { p.s.x = 1 }
func gn_8_w() { gn.ws.x = 1 }
func hgn_0_cm(_ p: inout HO) { p.gsn.o.m += 1 }
func ptr_0_cm(_ p: UnsafeMutablePointer<SN>) { p.pointee.o.m += 1 }
func cf_3_wa(_ p: CF) { p.c.a = [] }
func hcf_9_w(_ p: borrowing HO) { p.cf.os?.x = 1 }
func isn_19_wa(_ p: inout SN) { p[1].a = [] }
func hsn_13_cm(_ p: inout HO) { p.sn.oc?.m += 1 }
func opf_6_re(_ p: inout SC?) { _ = p!.rw.re() }
func csn_14_il(_ p: consuming SN) { if let z = p.oq?.x { use(z) } }
func hgn_15_ix(_ p: inout HO) { p.gsn.t.0.a[0] += 1 }
func ptr_0_w(_ p: UnsafeMutablePointer<SN>) { p.pointee.o.x = 1 }
func gt_9_c<T: PR>(_ p: inout T) { p.os?.x += 1 }
func dic_3_re(_ p: inout [Int: SC]) { _ = p[0]?.c.re() }
func gk_16_mu() { gk.ar[0].mu() }
func kn_12_r(_ p: HC) { use(p.sn.oo!.x) }
func kn_8_wm(_ p: HC) { p.sn.ws.m = 2 }
func gc_20_re() { _ = gc[b: 1].re() }
func isn_6_w(_ p: inout SN) { p.rw.x = 1 }
func bsc_19_cp(_ p: SC) { let z = p[1]; use(z.x) }
func hsc_1_cp(_ p: inout HO) { let z = p.sc.s; use(z.x) }
func ark_5_cp(_ p: [CF]) { let z = p[0].g; use(z.x) }
func gc_8_io() { io(&gc.ws.x) }
func kn_14_i(_ p: HC) { p.sn.oq?.a.append(1) }
func kf_4_re(_ p: HC) { _ = p.cf.q.re() }
func ark_17_c(_ p: [CF]) { p[0].u.x += 1 }
func hbn_13_w(_ p: borrowing HO) { p.bsn.oc?.x = 1 }
func dic_16_cm(_ p: inout [Int: SC]) { p[0]?.ar[0].m += 1 }
func ptr_3_re(_ p: UnsafeMutablePointer<SN>) { _ = p.pointee.c.re() }
func isn_12_wa(_ p: inout SN) { p.oo!.a = [] }
func gc_14_w() { gc.oq?.x = 1 }
func hgn_4_r(_ p: inout HO) { use(p.gsn.q.x) }
func isn_14_c(_ p: inout SN) { p.oq?.x += 1 }
func ark_7_r(_ p: [CF]) { use(p[0].rd.x) }
func ptr_10_cm(_ p: UnsafeMutablePointer<SN>) { p.pointee.os!.m += 1 }
func gc_17_wa() { gc.u.a = [] }
func gc_13_re() { _ = gc.oc?.re() }
func opf_15_w(_ p: inout SC?) { p!.t.0.x = 1 }
func gn_14_wa() { gn.oq?.a = [] }
func opc_20_r(_ p: CF?) { _ = p?[b: 1].x }
func ark_2_wa(_ p: [CF]) { p[0].ob.a = [] }
func co_15_i(_ p: CO) { p.t.0.a.append(1) }
func hsn_9_r(_ p: inout HO) { _ = p.sn.os?.x }
func co_13_w(_ p: CO) { p.oc?.x = 1 }
func bsn_2_i(_ p: borrowing SN) { p.ob.a.append(1) }
func ptc_10_as(_ p: UnsafeMutablePointer<SC>) { p[1].os! = p[1].os! }
func hgn_6_cm(_ p: inout HO) { p.gsn.rw.m += 1 }
func opt_3_i(_ p: inout SC?) { p?.c.a.append(1) }
func kc_17_c(_ p: HC) { p.sc.u.x += 1 }
func gc_0_w() { gc.o.x = 1 }
func hbs_20_cp(_ p: borrowing HO) { let z = p.sn[b: 1]; use(z.x) }
func kf_18_io(_ p: HC) { io(&p.cf.nc.x) }
func hcf_13_wm(_ p: borrowing HO) { p.cf.oc?.m = 2 }
func isn_8_mu(_ p: inout SN) { p.ws.mu() }
func kf_19_c(_ p: HC) { p.cf[1].x += 1 }
func csn_3_re(_ p: consuming SN) { _ = p.c.re() }
func hcf_19_cp(_ p: borrowing HO) { let z = p.cf[1]; use(z.x) }
func arr_19_c(_ p: inout [SC]) { p[0][1].x += 1 }
func kf_10_cp(_ p: HC) { let z = p.cf.os!; use(z.x) }
func hsn_2_cm(_ p: inout HO) { p.sn.ob.m += 1 }
func co_17_w(_ p: CO) { p.u.x = 1 }
func kc_8_c(_ p: HC) { p.sc.ws.x += 1 }
func kn_13_c(_ p: HC) { p.sn.oc?.x += 1 }
func hcf_10_mu(_ p: borrowing HO) { p.cf.os!.mu() }
func hgn_12_w(_ p: inout HO) { p.gsn.oo!.x = 1 }
func hsn_4_mu(_ p: inout HO) { p.sn.q.mu() }
func ptc_14_cm(_ p: UnsafeMutablePointer<SC>) { p[1].oq?.m += 1 }
func hsc_8_as(_ p: inout HO) { p.sc.ws = p.sc.ws }
func opc_9_w(_ p: CF?) { p?.os?.x = 1 }
func opc_17_re(_ p: CF?) { _ = p?.u.re() }
func isc_4_mu(_ p: inout SC) { p.q.mu() }
func ark_16_ix(_ p: [CF]) { p[0].ar[0].a[0] += 1 }
func gk_19_c() { gk[1].x += 1 }
func bsn_13_ix(_ p: borrowing SN) { p.oc?.a[0] += 1 }
func opc_16_r(_ p: CF?) { _ = p?.ar[0].x }
func isn_16_wm(_ p: inout SN) { p.ar[0].m = 2 }
func co_10_i(_ p: CO) { p.os!.a.append(1) }
func hsn_2_cp(_ p: inout HO) { let z = p.sn.ob; use(z.x) }
func co_19_wm(_ p: CO) { p[1].m = 2 }
func dic_6_r(_ p: inout [Int: SC]) { _ = p[0]?.rw.x }
func kc_8_io(_ p: HC) { io(&p.sc.ws.x) }
func hsc_10_wm(_ p: inout HO) { p.sc.os!.m = 2 }
func gn_3_wa() { gn.c.a = [] }
func ptc_4_wa(_ p: UnsafeMutablePointer<SC>) { p[1].q.a = [] }
func gn_17_wa() { gn.u.a = [] }
func hsn_4_cm(_ p: inout HO) { p.sn.q.m += 1 }
func ptc_11_wm(_ p: UnsafeMutablePointer<SC>) { p[1].oo?.m = 2 }
func hsc_17_cp(_ p: inout HO) { let z = p.sc.u; use(z.x) }
func opt_2_c(_ p: inout SC?) { p?.ob.x += 1 }
func gn_12_i() { gn.oo!.a.append(1) }
func co_11_wm(_ p: CO) { p.oo?.m = 2 }
func hcf_9_r(_ p: borrowing HO) { _ = p.cf.os?.x }
func dic_8_wa(_ p: inout [Int: SC]) { p[0]?.ws.a = [] }
func isc_9_il(_ p: inout SC) { if let z = p.os?.x { use(z) } }
func bsn_8_cp(_ p: borrowing SN) { let z = p.ws; use(z.x) }
func hcf_12_r(_ p: borrowing HO) { use(p.cf.oo!.x) }
func ptr_15_re(_ p: UnsafeMutablePointer<SN>) { _ = p.pointee.t.0.re() }
func gt_9_w<T: PR>(_ p: inout T) { p.os?.x = 1 }
func opt_14_mu(_ p: inout SC?) { p?.oq?.mu() }
func opf_14_cm(_ p: inout SC?) { p!.oq?.m += 1 }
func hbn_2_cp(_ p: borrowing HO) { let z = p.bsn.ob; use(z.x) }
func gc_8_mu() { gc.ws.mu() }
func hgn_14_w(_ p: inout HO) { p.gsn.oq?.x = 1 }
func hbn_4_r(_ p: borrowing HO) { use(p.bsn.q.x) }
func hsn_3_i(_ p: inout HO) { p.sn.c.a.append(1) }
func gk_14_wm() { gk.oq?.m = 2 }
func opt_4_wa(_ p: inout SC?) { p?.q.a = [] }
func ark_0_mu(_ p: [CF]) { p[0].o.mu() }
func dic_15_ix(_ p: inout [Int: SC]) { p[0]?.t.0.a[0] += 1 }
func opc_12_c(_ p: CF?) { p?.oo!.x += 1 }
func gc_3_ix() { gc.c.a[0] += 1 }
func isn_10_ix(_ p: inout SN) { p.os!.a[0] += 1 }
func kf_6_w(_ p: HC) { p.cf.rw.x = 1 }
func hbs_5_re(_ p: borrowing HO) { _ = p.sn.g.re() }
func opc_8_w(_ p: CF?) { p?.ws.x = 1 }
func gk_1_re() { _ = gk.s.re() }
func kf_16_c(_ p: HC) { p.cf.ar[0].x += 1 }
func dic_12_c(_ p: inout [Int: SC]) { p[0]?.oo!.x += 1 }
func ptr_2_cm(_ p: UnsafeMutablePointer<SN>) { p.pointee.ob.m += 1 }
func kn_19_as(_ p: HC) { p.sn[1] = p.sn[1] }
func ark_17_ix(_ p: [CF]) { p[0].u.a[0] += 1 }
func gc_9_cm() { gc.os?.m += 1 }
func opc_1_re(_ p: CF?) { _ = p?.s.re() }
func bsc_10_cp(_ p: SC) { let z = p.os!; use(z.x) }
func dic_0_ix(_ p: inout [Int: SC]) { p[0]?.o.a[0] += 1 }
func ptc_11_cm(_ p: UnsafeMutablePointer<SC>) { p[1].oo?.m += 1 }
func isn_12_mu(_ p: inout SN) { p.oo!.mu() }
func cf_13_ix(_ p: CF) { p.oc?.a[0] += 1 }
func hsn_0_r(_ p: inout HO) { use(p.sn.o.x) }
func hgn_4_mu(_ p: inout HO) { p.gsn.q.mu() }
func opt_13_wa(_ p: inout SC?) { p?.oc?.a = [] }
func hcf_12_ix(_ p: borrowing HO) { p.cf.oo!.a[0] += 1 }
func ptr_17_cm(_ p: UnsafeMutablePointer<SN>) { p.pointee.u.m += 1 }
func isc_17_wa(_ p: inout SC) { p.u.a = [] }
func hsc_6_io(_ p: inout HO) { io(&p.sc.rw.x) }
func ptc_14_il(_ p: UnsafeMutablePointer<SC>) { if let z = p[1].oq?.x { use(z) } }
func co_12_i(_ p: CO) { p.oo!.a.append(1) }
func hbn_20_io(_ p: borrowing HO) { io(&p.bsn[b: 1].x) }
func kn_4_wa(_ p: HC) { p.sn.q.a = [] }
func opt_15_i(_ p: inout SC?) { p?.t.0.a.append(1) }
func hsn_1_wa(_ p: inout HO) { p.sn.s.a = [] }
func arr_19_re(_ p: inout [SC]) { _ = p[0][1].re() }
func gc_14_mu() { gc.oq?.mu() }
func opf_11_re(_ p: inout SC?) { _ = p!.oo?.re() }
func hbs_20_i(_ p: borrowing HO) { p.sn[b: 1].a.append(1) }
func arr_20_cp(_ p: inout [SC]) { let z = p[0][b: 1]; use(z.x) }
func opf_9_wm(_ p: inout SC?) { p!.os?.m = 2 }
func gc_9_re() { _ = gc.os?.re() }
func hcf_0_r(_ p: borrowing HO) { use(p.cf.o.x) }
func hsc_3_mu(_ p: inout HO) { p.sc.c.mu() }
func hbn_12_io(_ p: borrowing HO) { io(&p.bsn.oo!.x) }
func opf_15_as(_ p: inout SC?) { p!.t.0 = p!.t.0 }
func hbn_0_i(_ p: borrowing HO) { p.bsn.o.a.append(1) }
func hbn_18_r(_ p: borrowing HO) { use(p.bsn.nc.x) }
func hsn_4_c(_ p: inout HO) { p.sn.q.x += 1 }
func opf_19_as(_ p: inout SC?) { p![1] = p![1] }
func hcf_19_w(_ p: borrowing HO) { p.cf[1].x = 1 }
func kn_20_cm(_ p: HC) { p.sn[b: 1].m += 1 }
func bsn_3_r(_ p: borrowing SN) { use(p.c.x) }
func isc_20_cp(_ p: inout SC) { let z = p[b: 1]; use(z.x) }
func kc_6_io(_ p: HC) { io(&p.sc.rw.x) }
func isc_13_re(_ p: inout SC) { _ = p.oc?.re() }
func isn_17_c(_ p: inout SN) { p.u.x += 1 }
func gt_5_r<T: PR>(_ p: inout T) { use(p.g.x) }
func gc_12_w() { gc.oo!.x = 1 }
func gc_0_i() { gc.o.a.append(1) }
func gk_0_cm() { gk.o.m += 1 }
func kc_11_re(_ p: HC) { _ = p.sc.oo?.re() }
func co_12_io(_ p: CO) { io(&p.oo!.x) }
func kf_14_cm(_ p: HC) { p.cf.oq?.m += 1 }
func ark_16_w(_ p: [CF]) { p[0].ar[0].x = 1 }
func kc_12_ix(_ p: HC) { p.sc.oo!.a[0] += 1 }
func kn_14_wm(_ p: HC) { p.sn.oq?.m = 2 }
func ptc_17_r(_ p: UnsafeMutablePointer<SC>) { use(p[1].u.x) }
func gk_18_i() { gk.nc.a.append(1) }
func opc_20_re(_ p: CF?) { _ = p?[b: 1].re() }
func opf_16_wa(_ p: inout SC?) { p!.ar[0].a = [] }
func hgn_19_w(_ p: inout HO) { p.gsn[1].x = 1 }
func gn_6_ix() { gn.rw.a[0] += 1 }
func ex_1_r(_ p: any PC) { use(p.s.x) }
func hbs_0_wa(_ p: borrowing HO) { p.sn.o.a = [] }
func kc_3_cm(_ p: HC) { p.sc.c.m += 1 }
func bsn_12_cm(_ p: borrowing SN) { p.oo!.m += 1 }
func opf_9_i(_ p: inout SC?) { p!.os?.a.append(1) }
func hsc_1_r(_ p: inout HO) { use(p.sc.s.x) }
func hcf_15_cm(_ p: borrowing HO) { p.cf.t.0.m += 1 }
func isc_13_wa(_ p: inout SC) { p.oc?.a = [] }
func hsn_15_ix(_ p: inout HO) { p.sn.t.0.a[0] += 1 }
func opf_0_cm(_ p: inout SC?) { p!.o.m += 1 }
func opt_7_il(_ p: inout SC?) { if let z = p?.rd.x { use(z) } }
func kc_1_cp(_ p: HC) { let z = p.sc.s; use(z.x) }
func bsn_12_w(_ p: borrowing SN) { p.oo!.x = 1 }
func kn_3_cm(_ p: HC) { p.sn.c.m += 1 }
func opt_8_cm(_ p: inout SC?) { p?.ws.m += 1 }
func kc_16_w(_ p: HC) { p.sc.ar[0].x = 1 }
func cf_12_r(_ p: CF) { use(p.oo!.x) }
func isn_20_cm(_ p: inout SN) { p[b: 1].m += 1 }
func kc_19_cm(_ p: HC) { p.sc[1].m += 1 }
func co_20_c(_ p: CO) { p[b: 1].x += 1 }
func gc_2_cm() { gc.ob.m += 1 }
func kc_8_ix(_ p: HC) { p.sc.ws.a[0] += 1 }
func hgn_9_mu(_ p: inout HO) { p.gsn.os?.mu() }
func hgn_0_c(_ p: inout HO) { p.gsn.o.x += 1 }
func isn_20_io(_ p: inout SN) { io(&p[b: 1].x) }
func co_8_w(_ p: CO) { p.ws.x = 1 }
func ptr_3_wm(_ p: UnsafeMutablePointer<SN>) { p.pointee.c.m = 2 }
func kc_17_as(_ p: HC) { p.sc.u = p.sc.u }
func kc_4_c(_ p: HC) { p.sc.q.x += 1 }
func opc_12_ix(_ p: CF?) { p?.oo!.a[0] += 1 }
func dic_12_cm(_ p: inout [Int: SC]) { p[0]?.oo!.m += 1 }
func opc_9_wa(_ p: CF?) { p?.os?.a = [] }
func arr_19_mu(_ p: inout [SC]) { p[0][1].mu() }
func arr_17_mu(_ p: inout [SC]) { p[0].u.mu() }
func co_0_cm(_ p: CO) { p.o.m += 1 }
func hgn_10_re(_ p: inout HO) { _ = p.gsn.os!.re() }
func gn_19_re() { _ = gn[1].re() }
func opc_0_w(_ p: CF?) { p?.o.x = 1 }
func gn_16_r() { use(gn.ar[0].x) }
func gn_2_r() { use(gn.ob.x) }
func isc_5_re(_ p: inout SC) { _ = p.g.re() }
func hgn_18_io(_ p: inout HO) { io(&p.gsn.nc.x) }
func hsn_20_io(_ p: inout HO) { io(&p.sn[b: 1].x) }
func hcf_9_re(_ p: borrowing HO) { _ = p.cf.os?.re() }
func opf_3_re(_ p: inout SC?) { _ = p!.c.re() }
func opf_17_r(_ p: inout SC?) { use(p!.u.x) }
func hsn_17_ix(_ p: inout HO) { p.sn.u.a[0] += 1 }
func hsn_10_i(_ p: inout HO) { p.sn.os!.a.append(1) }
func dic_19_i(_ p: inout [Int: SC]) { p[0]?[1].a.append(1) }
func co_16_re(_ p: CO) { _ = p.ar[0].re() }
func opt_7_r(_ p: inout SC?) { _ = p?.rd.x }
func co_6_re(_ p: CO) { _ = p.rw.re() }
func hcf_6_ix(_ p: borrowing HO) { p.cf.rw.a[0] += 1 }
func dic_16_ix(_ p: inout [Int: SC]) { p[0]?.ar[0].a[0] += 1 }
func co_9_wa(_ p: CO) { p.os?.a = [] }
func ptr_13_ix(_ p: UnsafeMutablePointer<SN>) { p.pointee.oc?.a[0] += 1 }
func ptr_10_r(_ p: UnsafeMutablePointer<SN>) { use(p.pointee.os!.x) }
func hsc_6_w(_ p: inout HO) { p.sc.rw.x = 1 }
func hsc_11_i(_ p: inout HO) { p.sc.oo?.a.append(1) }
func hgn_4_cp(_ p: inout HO) { let z = p.gsn.q; use(z.x) }
func dic_0_r(_ p: inout [Int: SC]) { _ = p[0]?.o.x }
func bsc_6_r(_ p: SC) { use(p.rw.x) }
func gc_17_w() { gc.u.x = 1 }
func ptr_4_ix(_ p: UnsafeMutablePointer<SN>) { p.pointee.q.a[0] += 1 }
func gn_13_wm() { gn.oc?.m = 2 }
func gn_9_re() { _ = gn.os?.re() }
func hgn_9_re(_ p: inout HO) { _ = p.gsn.os?.re() }
func gk_20_i() { gk[b: 1].a.append(1) }
func hcf_7_r(_ p: borrowing HO) { use(p.cf.rd.x) }
func ark_12_re(_ p: [CF]) { _ = p[0].oo!.re() }
func kf_20_wa(_ p: HC) { p.cf[b: 1].a = [] }
func hcf_19_re(_ p: borrowing HO) { _ = p.cf[1].re() }
func gcl_19_cp<T: PC>(_ p: T) { let z = p[1]; use(z.x) }
func opt_14_r(_ p: inout SC?) { _ = p?.oq?.x }
func hsn_11_il(_ p: inout HO) { if let z = p.sn.oo?.x { use(z) } }
func co_16_cm(_ p: CO) { p.ar[0].m += 1 }
func bsc_9_r(_ p: SC) { _ = p.os?.x }
func hcf_13_w(_ p: borrowing HO) { p.cf.oc?.x = 1 }
func ptc_10_io(_ p: UnsafeMutablePointer<SC>) { io(&p[1].os!.x) }
func hbn_3_wm(_ p: borrowing HO) { p.bsn.c.m = 2 }
func isc_1_re(_ p: inout SC) { _ = p.s.re() }
func opc_19_re(_ p: CF?) { _ = p?[1].re() }
func ptc_8_as(_ p: UnsafeMutablePointer<SC>) { p[1].ws = p[1].ws }
func gt_10_re<T: PR>(_ p: inout T) { _ = p.os!.re() }
func hgn_0_r(_ p: inout HO) { use(p.gsn.o.x) }
func gn_0_ix() { gn.o.a[0] += 1 }
func opt_2_wa(_ p: inout SC?) { p?.ob.a = [] }
func hbn_20_re(_ p: borrowing HO) { _ = p.bsn[b: 1].re() }
func kn_15_as(_ p: HC) { p.sn.t.0 = p.sn.t.0 }
func hsn_19_wm(_ p: inout HO) { p.sn[1].m = 2 }
func co_15_w(_ p: CO) { p.t.0.x = 1 }
func bsn_0_c(_ p: borrowing SN) { p.o.x += 1 }
