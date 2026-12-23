// lib/codegen: temporaries on the stack that never live at once share a slot.
//
// Lowering makes a slot for each struct of many fields that is a value in memory: a
// copy, a result, an argument. In a long function there are many, and few at a time.
//
// A slot counts as a temporary if whoever made it says so (CgSlot.temporary: what is in it
// means nothing until its one slotaddr was executed, each time, and nobody keeps the address
// longer than the uses that can be seen) and if its address goes nowhere but into loads,
// stores, sums and arguments of ordinary calls. It then lives from the slotaddr to the last
// use. This runs before the optimizer, which may move a slotaddr.
//
// Two temporaries are in each other's way if one lives where the other starts. The
// largest ones choose first. Nothing recurses; a function that is too large stays as it is.

final class CgSlotSharing {
    private let cfg = CgCFG()
    private let candidate = CgVec<Int32>()      // by slot; -1: not a temporary
    private let slots = CgVec<Int32>()          // the slot of each candidate
    private let starts = CgVec<Int32>()         // its slotaddr, -1 none so far, -2 not a temporary after all
    private let derived = CgVec<Int32>()        // by value: the candidate that it is an address in, or -1
    private let used = CgVec<UInt64>(), started = CgVec<UInt64>(), before = CgVec<UInt64>()    // by block
    private let live = CgVec<UInt64>(), conflicts = CgVec<UInt64>(), taken = CgVec<UInt64>()
    private let slotOfGroup = CgVec<Int32>(), groupOf = CgVec<Int32>()

    static let maxTemporaries = 2048, maxWords = 1 << 21

    func run(_ f: CgFunction) {
        candidate.fill(-1, f.slots.count); slots.removeAll()
        for s in 0..<Int32(f.slots.count) where f.slots[s].temporary { candidate[s] = Int32(slots.count); slots.append(s) }
        let n = slots.count, words = (n + 63) / 64
        if n < 2 || n > CgSlotSharing.maxTemporaries || words * f.blocks.count > CgSlotSharing.maxWords { return }
        cfg.build(f, layout: false)
        addresses(f, n)
        lives(f, words)
        collide(f, n, words)
        share(f, n, words)
    }

    /// Which values are addresses in which temporary; those whose address gets away are none.
    private func addresses(_ f: CgFunction, _ n: Int) {
        starts.fill(-1, n); derived.fill(-1, f.values.count)
        func away(_ v: Int32) { if v >= 0, derived[v] >= 0 { starts[derived[v]] = -2 } }
        // (Every definition comes before its uses in this order. What can't be reached is never executed.)
        for k in 0..<cfg.order.count {
            let blk = f.blocks[cfg.order[k]]
            for i in blk.first..<(blk.first + blk.count) {
                let x = f.insts[i]
                switch x.op {
                case .slotaddr:
                    let c = candidate[x.a]
                    if c < 0 { continue }
                    if starts[c] == -1 { starts[c] = i } else { starts[c] = -2 }
                    derived[x.result] = c
                case .add, .lea:
                    let a = derived[x.a], b = x.b >= 0 ? derived[x.b] : -1
                    if a >= 0 && b >= 0 { away(x.a); away(x.b) } else { derived[x.result] = max(a, b) }
                case .load, .icmp: break
                case .store: away(x.b)
                case .call: break
                case .callind: away(x.a)
                default: f.forEachUse(x) { away($0) }
                }
            }
        }
    }
    @inline(__always) private func temporary(_ v: Int32) -> Int32 {
        let c = derived[v]
        return c >= 0 && starts[c] >= 0 ? c : -1
    }

    /// Where a block begins with a temporary in use: `before`.
    private func lives(_ f: CgFunction, _ words: Int) {
        let size = f.blocks.count * words
        used.fill(0, size); started.fill(0, size); before.fill(0, size)
        for k in 0..<cfg.order.count {
            let b = cfg.order[k], blk = f.blocks[b], row = Int(b) * words
            for i in blk.first..<(blk.first + blk.count) {
                let x = f.insts[i]
                if x.op == .slotaddr {
                    let c = candidate[x.a]
                    if c >= 0 && starts[c] == i { started[row + Int(c) / 64] |= 1 << UInt64(c & 63) }
                    continue
                }
                f.forEachUse(x) {
                    let c = temporary($0)
                    if c < 0 { return }
                    let w = row + Int(c) / 64, bit: UInt64 = 1 << UInt64(c & 63)
                    if started[w] & bit == 0 { used[w] |= bit }
                }
            }
        }
        var changed = true
        while changed {
            changed = false
            var k = cfg.order.count - 1
            while k >= 0 {
                let b = Int(cfg.order[k]), row = b * words
                k -= 1
                for w in 0..<words {
                    var out: UInt64 = 0
                    for s in cfg.succStart[b]..<cfg.succStart[b + 1] { out |= before[Int(cfg.succs[s]) * words + w] }
                    let new = used[row + w] | (out & ~started[row + w])
                    if new != before[row + w] { before[row + w] = new; changed = true }
                }
            }
        }
    }

    private func collide(_ f: CgFunction, _ n: Int, _ words: Int) {
        conflicts.fill(0, n * words); live.fill(0, words)
        for k in 0..<cfg.order.count {
            let b = Int(cfg.order[k]), blk = f.blocks[b]
            for w in 0..<words {
                live[w] = 0
                for s in cfg.succStart[b]..<cfg.succStart[b + 1] { live[w] |= before[Int(cfg.succs[s]) * words + w] }
            }
            var i = blk.first + blk.count - 1
            while i >= blk.first {
                let x = f.insts[i]
                if x.op == .slotaddr {
                    let c = candidate[x.a]
                    if c >= 0 && starts[c] == i {
                        live[Int(c) / 64] &= ~(1 << UInt64(c & 63))
                        for w in 0..<words {
                            var m = live[w]
                            conflicts[Int(c) * words + w] |= m
                            while m != 0 {
                                let d = w * 64 + m.trailingZeroBitCount
                                m &= m - 1
                                conflicts[d * words + Int(c) / 64] |= 1 << UInt64(c & 63)
                            }
                        }
                    }
                } else {
                    f.forEachUse(x) { let c = temporary($0); if c >= 0 { live[Int(c) / 64] |= 1 << UInt64(c & 63) } }
                }
                i -= 1
            }
        }
    }

    private func share(_ f: CgFunction, _ n: Int, _ words: Int) {
        var order: [Int32] = []
        for c in 0..<Int32(n) where starts[c] >= 0 { order.append(c) }
        if order.count < 2 { return }
        order.sort { let a = f.slots[slots[$0]].size, b = f.slots[slots[$1]].size; return a != b ? a > b : $0 < $1 }
        slotOfGroup.removeAll(); taken.removeAll(); groupOf.fill(-1, n)
        for c in order {
            let row = Int(c) * words, s = f.slots[slots[c]]
            var g = 0
            while g < slotOfGroup.count {
                var free = true
                for w in 0..<words where conflicts[row + w] & taken[g * words + w] != 0 { free = false; break }
                if free { break }
                g += 1
            }
            if g == slotOfGroup.count { slotOfGroup.append(slots[c]); for _ in 0..<words { taken.append(0) } }
            taken[g * words + Int(c) / 64] |= 1 << UInt64(c & 63)
            groupOf[c] = Int32(g)
            // (The first one of a group is its largest.)
            if f.slots[slotOfGroup[g]].align < s.align { f.slots[slotOfGroup[g]].align = s.align }
        }
        for c in order { f.insts[starts[c]].a = slotOfGroup[groupOf[c]] }
    }
}
