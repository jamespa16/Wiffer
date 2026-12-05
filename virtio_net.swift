// Part 7 (Phase 7A2): virtio-net. VK1d: over the virtio 1.x PCI transport
// (VirtioModern, virtio_pci.swift); the legacy I/O-port path is gone.
//
// Queue 0 is rx, queue 1 is tx (VirtQueue, virtqueue.swift). Features: MAC
// and STATUS (plus VERSION_1), so there are no offloads and every frame is
// preceded by the 12-byte virtio_net_hdr (with VERSION_1 the num_buffers
// field is always there; all zero on tx, ignored on rx). Rx has up to 256
// preposted 2 KiB buffers from one contiguous frame run; a consumed buffer is
// copied into a Packet and immediately reposted. Tx has a ring of 2 KiB
// bounce buffers (a slot is reclaimed when the device reports it used).
// Physical memory is identity-mapped, so pointers are also DMA addresses.
//
// Phase 7F: MSI-X. When the function has an MSI-X capability and the x2APIC
// is on, table entry 0 is aimed at CPU 0's LAPIC with vector 0x50
// (`Vector.net`) and both queues are bound to it through common_cfg; rx
// interrupts are on (avail flags 0). The tx queue keeps its interrupts
// suppressed: tx slots are reclaimed on the next send, so a tx completion
// has nothing to wake. The handler (netInterrupt) only counts, sets a flag
// and unparks netd. Polling from the main loop stays as the fallback (and is
// all there is without MSI-X).
//
// CPU 0 only, no locks.

enum VirtioNetFeature {
    static let mac: UInt64 = 1 << 5
    static let status: UInt64 = 1 << 16
}

/// struct virtio_net_hdr with VIRTIO_F_VERSION_1: flags, gso_type, hdr_len,
/// gso_size, csum_start, csum_offset, num_buffers.
let virtioNetHeaderSize = 12

final class VirtioNet: NetDevice {
    static let bufferSize = 2048
    let pci: PCIDevice
    let transport: VirtioModern
    var rx: VirtQueue
    var tx: VirtQueue
    let rxCount: Int
    let rxBufPhys: UInt
    let rxBufFrames: Int
    let txCount: Int
    let txBufPhys: UInt
    let txBufFrames: Int
    /// Free tx slots.
    var txFree: [Int] = []
    let hasStatus: Bool
    var polls: UInt64 = 0
    /// MSI-X vector in use (nil: polled only).
    var msixVector: UInt8? = nil

    private init(transport: VirtioModern, mac: MACAddr, hasStatus: Bool, rx: VirtQueue, tx: VirtQueue,
                 rxCount: Int, rxBufPhys: UInt, rxBufFrames: Int, txCount: Int, txBufPhys: UInt, txBufFrames: Int) {
        self.pci = transport.pci
        self.transport = transport
        self.hasStatus = hasStatus
        self.rx = rx
        self.tx = tx
        self.rxCount = rxCount
        self.rxBufPhys = rxBufPhys
        self.rxBufFrames = rxBufFrames
        self.txCount = txCount
        self.txBufPhys = txBufPhys
        self.txBufFrames = txBufFrames
        super.init(name: "eth0", mac: mac, mtu: 1500)
        txFree.reserveCapacity(txCount)
        for i in 0..<txCount { txFree.append(i) }
    }

    /// Run the virtio 1.x init sequence on one PCI function. nil (with a
    /// message) if the device isn't usable.
    static func probe(_ dev: PCIDevice) -> VirtioNet? {
        guard let v = VirtioModern.open(dev, name: "eth0") else { return nil }
        guard v.deviceFeatures & VirtioNetFeature.mac != 0 else { return v.fail("device has no MAC feature") }
        guard v.negotiate(VirtioNetFeature.mac | VirtioNetFeature.status) else { return nil }
        // Phase 7F: MSI-X before the queues (they bind to its vector).
        let msix = v.enableMSIX(vector: Vector.net) // (probe: CPU 0)
        guard var rxq = v.setupQueue(0, maxSize: 256) else { return v.fail("rx queue unusable") }
        guard let txq = v.setupQueue(1, maxSize: 256) else { return v.fail("tx queue unusable") }
        let vectorOK = msix && rxq.vectorBound && txq.vectorBound
        if vectorOK {
            rxq.suppressInterrupts(false) // rx interrupts on
        } else {
            if msix { print("eth0: the device refused the MSI-X queue vector; polling") }
            v.disableINTx()
        }
        let rxCount = min(rxq.size, 256), txCount = min(txq.size, 128)
        let rxFrames = rxCount * bufferSize / frameSize, txFrames = txCount * bufferSize / frameSize
        guard let rxPhys = pmm.allocate(count: rxFrames) else { return v.fail("no memory for rx buffers") }
        guard let txPhys = pmm.allocate(count: txFrames) else {
            pmm.free(rxPhys, count: rxFrames)
            return v.fail("no memory for tx buffers")
        }
        pmm.identity(txPhys).initializeMemory(as: UInt8.self, repeating: 0, count: txFrames * frameSize)

        var mac: UInt64 = 0
        for i in 0..<6 { mac = mac << 8 | UInt64(v.config8(i) ?? 0) }

        for i in 0..<rxCount {
            rxq.setDescriptor(i, rxPhys + UInt(i * bufferSize), bufferSize, VirtqDesc.write)
            rxq.publish(i)
        }
        rxq.commit()
        let nic = VirtioNet(transport: v, mac: mac, hasStatus: v.has(VirtioNetFeature.status),
                            rx: rxq, tx: txq, rxCount: rxCount, rxBufPhys: rxPhys, rxBufFrames: rxFrames,
                            txCount: txCount, txBufPhys: txPhys, txBufFrames: txFrames)
        if vectorOK { nic.msixVector = Vector.net }
        v.driverOK()
        rxq.notify() // rx buffers are available
        return nic
    }

    override var linkUp: Bool {
        guard hasStatus else { return true }
        return (transport.config16(6) ?? 0) & 1 != 0
    }

    override var hasWork: Bool { rx.hasUsed }

    override func poll() {
        polls &+= 1
        var reposted = false
        var budget = 256
        while budget > 0, let (id, len) = rx.popUsed() {
            budget -= 1
            let frameLength = len - virtioNetHeaderSize
            if id >= 0, id < rxCount, frameLength > 0, len <= VirtioNet.bufferSize {
                let p = Packet.make()
                p.start = 0
                p.end = frameLength
                let src = pmm.identity(rxBufPhys + UInt(id * VirtioNet.bufferSize + virtioNetHeaderSize))
                p.buf.withUnsafeMutableBytes { $0.baseAddress!.copyMemory(from: src, byteCount: frameLength) }
                deliver(p)
            } else {
                counters.rxDropped += 1
            }
            if id >= 0, id < rxCount {
                rx.publish(id)
                reposted = true
            }
        }
        if reposted {
            rx.commit()
            rx.notify()
        }
    }

    private func reclaimTx() {
        while let (id, _) = tx.popUsed() {
            if id >= 0, id < txCount, !txFree.contains(id) { txFree.append(id) }
        }
    }

    override func send(_ p: Packet) {
        defer { p.release() }
        reclaimTx()
        // Ethernet minimum is 60 bytes before the FCS.
        let frameLength = max(p.length, 60)
        guard p.length <= mtu + 14, let slot = txFree.popLast() else { counters.txDropped += 1; return }
        let base = pmm.identity(txBufPhys + UInt(slot * VirtioNet.bufferSize))
        base.initializeMemory(as: UInt8.self, repeating: 0, count: virtioNetHeaderSize)
        let body = base + virtioNetHeaderSize
        p.buf.withUnsafeBytes { body.copyMemory(from: $0.baseAddress! + p.start, byteCount: p.length) }
        if frameLength > p.length { (body + p.length).initializeMemory(as: UInt8.self, repeating: 0, count: frameLength - p.length) }
        tx.setDescriptor(slot, txBufPhys + UInt(slot * VirtioNet.bufferSize), virtioNetHeaderSize + frameLength, 0)
        tx.publish(slot)
        tx.commit()
        tx.notify()
        countTx(p.length)
    }
}

/// MSI-X interrupts taken (all CPUs; only CPU 0 is targeted).
var netInterrupts: UInt64 = 0
/// Set by the interrupt, cleared by netd when it polls.
var netIRQPending = false

/// Vector 0x50 (Vector.net), from interrupt_dispatch. No allocation: count,
/// set the flag, unpark netd, EOI.
func netInterrupt() {
    netInterrupts &+= 1
    entropyAddInterrupt(3)
    netIRQPending = true
    if let t = netdTask {
        schedLock.acquire()
        unparkLocked(t)
        schedLock.release()
    }
    if x2apicEnabled { apicEOI() }
}
