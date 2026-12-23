// What a coroutine lends: read and changed through it.
struct Pt { var x = 0; var os: Int? = nil }; final class Buf { var x = 0 }
struct SN: ~Copyable { let o: Buf; var s = Pt(); var os: Pt? = nil }
struct HO: ~Copyable { var sn: SN; var gsn: SN { _read { yield sn } _modify { yield &sn } }; var bsn: SN { _read { yield sn } } }
final class KO { var sn: SN; init(_ s: consuming SN) { sn = s }; var bsn: SN { _read { yield sn } } }
func a1(_ p: inout HO) -> Int { p.bsn.o.x }
func a2(_ p: borrowing HO) -> Int { p.bsn.o.x }
func a3(_ p: inout HO) -> Int { p.gsn.o.x }
func a4(_ p: borrowing HO) -> Int { p.gsn.o.x }
func a5(_ p: inout HO) { p.bsn.o.x += 1 }
func a6(_ p: borrowing HO) { p.bsn.o.x += 1 }
func a7(_ p: inout HO) { p.gsn.o.x += 1 }
func b1(_ p: inout HO) -> Int { p.bsn.s.x }
func b2(_ p: borrowing HO) -> Int { p.bsn.s.x }
func b3(_ p: inout HO) -> Int? { p.bsn.os?.x }
func b4(_ p: borrowing HO) -> Int? { p.bsn.os?.x }
func b5(_ p: consuming HO) -> Int { p.bsn.s.x + p.bsn.o.x }
func b6(_ p: consuming HO) -> Int { p.bsn.o.x += 1; let q = HO(sn: SN(o: Buf())); q.bsn.o.x = 2; return q.bsn.o.x }
func c1(_ p: KO) -> Int { p.bsn.o.x }
func c2(_ p: KO) { p.bsn.o.x += 1; p.bsn.o.x = 1 }
func c3(_ p: KO) { let b = p.bsn.o; b.x = 1 }
