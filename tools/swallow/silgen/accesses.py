# Writes a Swift file with accesses of every kind: a value (29), a member of it (21), a use
# (about 12), one function a line, in an order that is always the same.
#   accesses.py OUT PART    parts 0 to 6, 1200 functions each; generated.sh compares them
import sys,itertools,random
out,part=sys.argv[1],int(sys.argv[2])
members='''let o: Buf; var s = Pt(); var ob: Buf; var c: Buf { o }; var q: Pt { get { Pt() } set { } }; var g: Pt { Pt() }; var rw: Pt { _read { yield s } _modify { yield &s } }; var rd: Pt { _read { yield s } }; var ws: Pt = Pt() { didSet { } }; var os: Pt? = nil; var oo: Buf? = nil; var oc: Buf? { nil }; var oq: Pt? { get { nil } set { } }; var t = (Pt(), 1); var ar: [Pt] = []; unowned(unsafe) var u: Buf; var nc: NP; subscript(i: Int) -> Pt { get { Pt() } set { } }; subscript(b b: Int) -> Buf { o }'''
decls='''// Accesses to members of members, by way of values of every kind.
struct Pt { var x = 0; var a: [Int] = []; var m: Int { get { 1 } set { } }; mutating func mu() {}; func re() -> Int { x } }
struct NP: ~Copyable { var x = 0; var a: [Int] = []; var m: Int { get { 1 } set { } }; mutating func mu() {}; borrowing func re() -> Int { x } }
final class Buf { var x = 0; var a: [Int] = []; var m: Int { get { 1 } set { } }; func mu() {}; func re() -> Int { x } }
func use(_ x: Int) {}; func io(_ x: inout Int) {}
struct SC { MEM; init(_ b: Buf) { o = b; ob = b; u = b; fatalError() } }
struct SN: ~Copyable { MEM; init(_ b: Buf) { o = b; ob = b; u = b; nc = NP() } }
final class CF { MEM; init(_ b: Buf) { o = b; ob = b; u = b; nc = NP() } }
class CO { MEM; init(_ b: Buf) { o = b; ob = b; u = b; nc = NP() } }
protocol PR { var s: Pt { get set }; var o: Buf { get }; var os: Pt? { get set }; var g: Pt { get }; var nc: NP { get set } ; subscript(i: Int) -> Pt { get set } }
protocol PC: AnyObject { var s: Pt { get set }; var o: Buf { get }; var os: Pt? { get set }; var g: Pt { get }; subscript(i: Int) -> Pt { get set } }
nonisolated(unsafe) var gc = SC(Buf()); nonisolated(unsafe) var gn = SN(Buf()); nonisolated(unsafe) var gk = CF(Buf())
struct HO: ~Copyable { var sn: SN; var sc: SC; let cf: CF; var gsn: SN { _read { yield sn } _modify { yield &sn } }; var bsn: SN { _read { yield sn } } }
final class HC { var sn: SN; var sc: SC; var cf: CF; init(_ a: consuming SN, _ b: SC, _ c: CF) { sn = a; sc = b; cf = c } }
'''.replace('struct SC { MEM','struct SC { '+members.replace('; var nc: NP','')).replace('MEM',members)
bases={'bsc':('_ p: SC','p'),'isc':('_ p: inout SC','p'),'bsn':('_ p: borrowing SN','p'),'isn':('_ p: inout SN','p'),'csn':('_ p: consuming SN','p'),'cf':('_ p: CF','p'),'co':('_ p: CO','p'),
 'gt':('<T: PR>(_ p: inout T','p'),'gb':('<T: PR>(_ p: T','p'),'gcl':('<T: PC>(_ p: T','p'),'ex':('_ p: any PC','p'),'gc':('','gc'),'gn':('','gn'),'gk':('','gk'),'opt':('_ p: inout SC?','p?'),'opf':('_ p: inout SC?','p!'),'opc':('_ p: CF?','p?'),
 'hsn':('_ p: inout HO','p.sn'),'hsc':('_ p: inout HO','p.sc'),'hcf':('_ p: borrowing HO','p.cf'),'hgn':('_ p: inout HO','p.gsn'),'hbn':('_ p: borrowing HO','p.bsn'),'hbs':('_ p: borrowing HO','p.sn'),'kn':('_ p: HC','p.sn'),'kc':('_ p: HC','p.sc'),'kf':('_ p: HC','p.cf'),
 'arr':('_ p: inout [SC]','p[0]'),'ark':('_ p: [CF]','p[0]'),'dic':('_ p: inout [Int: SC]','p[0]?'),'ptr':('_ p: UnsafeMutablePointer<SN>','p.pointee'),'ptc':('_ p: UnsafeMutablePointer<SC>','p[1]')}
mem=['o','s','ob','c','q','g','rw','rd','ws','os?','os!','oo?','oo!','oc?','oq?','t.0','ar[0]','u','nc','[1]','[b: 1]']
leaf=['x','a','m']
def uses(b):
    q='?' in b
    e=b+'.x'; a=b+'.a'; m=b+'.m'
    yield 'r','_ = '+e if q else 'use('+e+')'
    yield 'w',e+' = 1'; yield 'wa',a+' = []'; yield 'c',e+' += 1'; yield 'i',a+'.append(1)'; yield 'ix',a+'[0] += 1'; yield 'wm',m+' = 2'; yield 'cm',m+' += 1'
    yield 'mu',b+'.mu()'; yield 're','_ = '+b+'.re()'
    if not q: yield 'io','io(&'+e+')'; yield 'cp','let z = '+b+'; use(z.x)'; yield 'as',b+' = '+b
    else: yield 'il','if let z = '+b+'.x { use(z) }'
fs=[]
for bn,(ps,b) in bases.items():
    for i,m in enumerate(mem):
        path=b+(m if m[0]=='[' else '.'+m)
        for un,u in uses(path):
            pre='' if ps.startswith('<') else '('
            fs.append('func %s_%d_%s%s%s) { %s }'%(bn,i,un,pre,ps,u))
random.Random(7).shuffle(fs)
n=1200; fs=fs[part*n:(part+1)*n]
open(out,'w').write(decls+'\n'.join(fs)+'\n'); print(len(fs))
