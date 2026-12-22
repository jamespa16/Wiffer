// lib/codegen: parallel moves. The moves in one gap all read before any of
// them writes; this orders them, and breaks cycles.

struct CgStep {
    enum Kind: UInt8 {
        case move       // src -> dst
        case swap       // exchange two general registers
        case save       // src -> a temporary on the stack
        case restore    // the temporary -> dst
        case remat      // make constant vreg in dst
    }
    var kind: Kind
    var src: Int32 = -1, dst: Int32 = -1
    var vreg: Int32 = -1
}

final class CgMoveResolver {
    let steps = CgVec<CgStep>()
    private let readers = CgVec<Int32>()      // per location: pending moves reading it
    private let writer = CgVec<Int32>()       // per location: the pending move writing it, or -1
    private let ready = CgVec<Int32>()

    func prepare(slots: Int) {
        readers.fill(0, Int(cgSlotBase) + slots)
        writer.fill(-1, Int(cgSlotBase) + slots)
    }

    /// Order moves[from..<to] into `steps`.
    func resolve(_ moves: CgVec<CgMove>, _ from: Int, _ to: Int) {
        steps.removeAll()
        if to == from + 1 {
            let x = moves[from]
            steps.append(CgStep(kind: x.src < 0 ? .remat : .move, src: x.src, dst: x.dst, vreg: x.vreg))
            return
        }
        for i in from..<to {
            let x = moves[i]
            if x.src < 0 { continue }
            if writer[x.dst] >= 0 { continue }     // the same move twice
            readers[x.src] += 1
            writer[x.dst] = Int32(i)
        }
        ready.removeAll()
        for i in from..<to {
            let x = moves[i]
            if x.src >= 0 && writer[x.dst] == Int32(i) && readers[x.dst] == 0 { ready.append(Int32(i)) }
        }
        func drain() {
            while ready.count > 0 {
                let i = ready[ready.count - 1]
                ready.removeLast()
                let x = moves[i]
                writer[x.dst] = -1
                steps.append(CgStep(kind: .move, src: x.src, dst: x.dst, vreg: x.vreg))
                readers[x.src] -= 1
                if readers[x.src] == 0 && writer[x.src] >= 0 { ready.append(writer[x.src]) }
            }
        }
        drain()
        // What is left are cycles: every location in one is read once.
        for i in from..<to {
            let x = moves[i]
            if x.src < 0 || writer[x.dst] != Int32(i) { continue }
            var general = true, at = x.dst, reader = x.vreg
            repeat {
                if at >= 16 { general = false }
                reader = moves[writer[at]].vreg
                at = moves[writer[at]].src
            } while at != x.dst
            if general {
                // dst <- src <- ... : swapping dst with src puts dst right,
                // and moves the value dst had to where src's is wanted next.
                at = x.dst
                while true {
                    let y = moves[writer[at]]
                    writer[at] = -1
                    readers[y.src] = 0
                    if y.src == x.dst { break }
                    steps.append(CgStep(kind: .swap, src: y.src, dst: at, vreg: y.vreg))
                    at = y.src
                }
            } else {
                // The value in x.dst belongs to the cycle's last move.
                steps.append(CgStep(kind: .save, src: x.dst, vreg: reader))
                at = x.dst
                while true {
                    let y = moves[writer[at]]
                    writer[at] = -1
                    readers[y.src] = 0
                    if y.src == x.dst { steps.append(CgStep(kind: .restore, dst: at, vreg: y.vreg)); break }
                    steps.append(CgStep(kind: .move, src: y.src, dst: at, vreg: y.vreg))
                    at = y.src
                }
            }
        }
        for i in from..<to where moves[i].src < 0 {
            steps.append(CgStep(kind: .remat, dst: moves[i].dst, vreg: moves[i].vreg))
        }
    }
}
