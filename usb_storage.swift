// USB8 (USB_ROADMAP.md): USB mass storage, Bulk-Only Transport with SCSI,
// as a BlockDevice (sda, sdb, ...) that FAT32 mounts like virtio-blk's vda.
//
// Bulk endpoints get transfer rings at configuration (configureEndpoints,
// xhci_transfer.swift), for a mass storage interface only (08/06/50).
// Bulk transfers are synchronous, like control transfers: the TD goes on
// the endpoint's ring (one Normal TRB per piece of the buffer that doesn't
// cross a 64 KiB boundary, chained, ISP on IN, IOC on the last), its
// doorbell is rung, and the caller drains the event ring until the TD's
// event, an error or a timeout (`bulkTransfer`). A short packet ends the
// TD early: the rest of its TRBs are freed with it (QEMU, like real
// controllers, sends no event for the last TRB then; one that does is
// swallowed). Never from the event path: from enumeration (attach) and
// from block I/O, which runs on CPU 0 (the VFS is CPU-0-only, onCPU0) and
// never yields, so it can't interleave with the main loop's drain.
//
// Bulk-Only Transport (usb_bot.swift parses): CBW OUT, data, CSW IN, the
// tag checked. Errors per the BOT spec: a stalled data stage → clear the
// halt and read the CSW; a stalled CSW → clear the halt and read it once
// more; a failed CBW, a phase error, an invalid CSW (length, signature,
// tag, status, residue), a timeout or a transaction error → reset recovery
// (Bulk-Only Mass Storage Reset, CLEAR_FEATURE(ENDPOINT_HALT) on bulk IN
// then OUT). A stall halts the xHCI endpoint too: Reset Endpoint + Set TR
// Dequeue Pointer (recoverEndpoint) first, then CLEAR_FEATURE to the device.
// CSW status 1 (command failed) → REQUEST SENSE.
//
// SCSI at attach: GET MAX LUN (LUN 0 is used), INQUIRY, TEST UNIT READY
// (retried after REQUEST SENSE says UNIT ATTENTION, waited on NOT READY),
// READ CAPACITY(10). 512-byte blocks only (anything else is logged and not
// offered as a disk). READ(10)/WRITE(10) through a 64 KiB DMA buffer, a
// unit attention retried once; flush is SYNCHRONIZE CACHE(10) (a device
// that rejects it has no cache to flush).
//
// Lifecycle: the disk (USBDisk) names its device by slot and id, never by
// reference. Unplug (or a controller reset, or the device disabled):
// usbDetachClassDrivers → usbStorageDetach marks the disk gone (every
// later read, write and flush throws .io) and drops it from blockDevices;
// a FAT volume still mounted on it keeps the object and gets I/O errors
// until `umount` (which ignores the failing sync). The device's frames
// (bulk rings, the BOT buffers) are freed with the device.

/// One bulk endpoint (USB8): a transfer ring and counters.
final class USBBulkEndpoint {
    let descriptor: USBEndpointDescriptor
    let interfaceNumber: UInt8
    let dci: UInt8
    var ring: XHCIProducerRing
    let ringPhys: UInt
    var transfers: UInt64 = 0
    var bytes: UInt64 = 0
    var errors: UInt64 = 0
    var stalls = 0
    /// The last TRB of a TD a short packet ended early (freed then): a
    /// late event for it is not stray.
    var skippedLast: UInt64 = 0

    init(descriptor: USBEndpointDescriptor, interfaceNumber: UInt8, ring: XHCIProducerRing, ringPhys: UInt) {
        self.descriptor = descriptor; self.interfaceNumber = interfaceNumber
        dci = xhciEndpointDCI(address: descriptor.address)
        self.ring = ring; self.ringPhys = ringPhys
    }

    var isIn: Bool { descriptor.isIn }
}

/// Where a synchronous bulk transfer stands (one at a time, CPU 0).
struct USBBulkWait {
    var slot: UInt8 = 0
    var dci: UInt8 = 0
    /// Ring index of the TD's first TRB, and the last TRB's address.
    var firstIndex = 0
    var lastTRB: UInt64 = 0
    var done = false
    var code: UInt8 = 0
    /// The TRB the ending event named, and its residual.
    var eventTRB: UInt64 = 0
    var residual: UInt32 = 0
}

/// The largest bulk transfer `bulkTransfer` takes (the TD fits the ring).
let usbBulkMaxTransfer = 1 << 20

/// The storage driver's DMA data buffer: 16 frames, 64 KiB = 128 sectors a command.
let usbStorageDataFrames = 16

/// A mass storage interface this driver takes: class 08, SCSI transparent
/// command set (06), Bulk-Only Transport (0x50).
func usbStorageInterface(_ d: USBInterfaceDescriptor) -> Bool {
    d.interfaceClass == USBClass.massStorage && d.interfaceSubClass == 0x06 && d.interfaceProtocol == 0x50
}

enum USBStorageError: Error, Equatable {
    /// The device went away (unplugged, torn down).
    case gone
    /// A bulk or control transfer failed (after recovery).
    case transport(USBError)
    /// An invalid CSW or a phase error (reset recovery done).
    case protocolError(USBBOTError)
    /// CSW status 1: the command failed; the sense data, if REQUEST SENSE worked.
    case failed(SCSISense?)
    /// A response that doesn't parse, or less data than needed.
    case badResponse
}

func usbBOTErrorName(_ e: USBBOTError) -> String {
    switch e {
    case .badLength: return "CSW length"
    case .badSignature: return "CSW signature"
    case .tagMismatch: return "CSW tag mismatch"
    case .phaseError: return "phase error"
    case .invalid: return "invalid CSW"
    }
}

func scsiSenseName(_ s: SCSISense?) -> String {
    guard let s else { return "no sense data" }
    let keys = ["NO SENSE", "RECOVERED ERROR", "NOT READY", "MEDIUM ERROR", "HARDWARE ERROR", "ILLEGAL REQUEST",
                "UNIT ATTENTION", "DATA PROTECT", "BLANK CHECK", "VENDOR SPECIFIC", "COPY ABORTED", "ABORTED COMMAND",
                "key 12", "VOLUME OVERFLOW", "MISCOMPARE", "key 15"]
    return "\(keys[Int(s.key & 0xF)]) asc 0x\(hexDigits(UInt64(s.asc), 2))/0x\(hexDigits(UInt64(s.ascq), 2))"
}

func usbStorageErrorName(_ e: USBStorageError) -> String {
    switch e {
    case .gone: return "device gone"
    case .transport(let u): return usbErrorName(u)
    case .protocolError(let b): return usbBOTErrorName(b)
    case .failed(let s): return "command failed (\(scsiSenseName(s)))"
    case .badResponse: return "bad response"
    }
}

/// The mass storage class driver's state for one device (owned by the
/// device; frees nothing itself: its frames are in `dev.classFrames`).
final class USBStorage {
    let interfaceNumber: UInt8
    let bulkIn: USBBulkEndpoint
    let bulkOut: USBBulkEndpoint
    /// One frame: the CBW at 0, the CSW at 512.
    let ioPhys: UInt
    /// `usbStorageDataFrames` frames: the data stage.
    let dataPhys: UInt
    var tag: UInt32 = 0
    var maxLUN: UInt8 = 0
    var inquiry: SCSIInquiry? = nil
    var capacity: SCSICapacity? = nil
    var disk: USBDisk? = nil
    /// SYNCHRONIZE CACHE is accepted (cleared when the device rejects it).
    var canSync = true
    // Counters (`usb`, `lsusb`).
    var commands: UInt64 = 0
    var failed: UInt64 = 0
    var resets = 0
    var lastSense: SCSISense? = nil
    var problem = ""

    init(interface: UInt8, bulkIn: USBBulkEndpoint, bulkOut: USBBulkEndpoint, ioPhys: UInt, dataPhys: UInt) {
        interfaceNumber = interface; self.bulkIn = bulkIn; self.bulkOut = bulkOut
        self.ioPhys = ioPhys; self.dataPhys = dataPhys
    }

    var dataBytes: Int { usbStorageDataFrames * frameSize }
    var dataSectors: Int { dataBytes / sectorSize }
}

/// A USB disk: a BlockDevice whose I/O goes through its device's BOT
/// driver. Holds the device's slot and id only; `gone` once detached.
final class USBDisk: BlockDevice {
    let slot: UInt8
    let deviceID: Int
    var gone = false
    var ioErrors: UInt64 = 0

    init(name: String, sectors: UInt64, slot: UInt8, deviceID: Int) {
        self.slot = slot; self.deviceID = deviceID
        super.init(name: name, sectorCount: sectors)
    }

    /// The live device and its driver, or .io.
    func resolve() throws(BlockError) -> (XHCIController, USBDevice, USBStorage) {
        guard !gone, let c = xhciController, c.running, let dev = c.device(slot), dev.id == deviceID,
              !dev.released, dev.connected, let st = dev.storage else { throw .io }
        return (c, dev, st)
    }

    override func readSectors(_ lba: UInt64, count: Int, into buf: UnsafeMutableRawBufferPointer) throws(BlockError) {
        diskOperationLock.acquire()
        defer { diskOperationLock.release() }
        var done = 0
        while done < count {
            let (c, dev, st) = try resolve() // again per chunk: it may have gone meanwhile
            let n = min(count - done, st.dataSectors)
            do throws(USBStorageError) {
                try c.storageTransfer(dev, st, write: false, lba: lba + UInt64(done), count: n)
            } catch {
                ioErrors &+= 1
                throw .io
            }
            (buf.baseAddress! + done * sectorSize).copyMemory(from: pmm.identity(st.dataPhys), byteCount: n * sectorSize)
            done += n
        }
    }

    override func writeSectors(_ lba: UInt64, count: Int, from buf: UnsafeRawBufferPointer) throws(BlockError) {
        diskOperationLock.acquire()
        defer { diskOperationLock.release() }
        var done = 0
        while done < count {
            let (c, dev, st) = try resolve()
            let n = min(count - done, st.dataSectors)
            pmm.identity(st.dataPhys).copyMemory(from: buf.baseAddress! + done * sectorSize, byteCount: n * sectorSize)
            do throws(USBStorageError) {
                try c.storageTransfer(dev, st, write: true, lba: lba + UInt64(done), count: n)
            } catch {
                ioErrors &+= 1
                throw .io
            }
            done += n
        }
    }

    override func flush() throws(BlockError) {
        diskOperationLock.acquire()
        defer { diskOperationLock.release() }
        let (c, dev, st) = try resolve()
        guard st.canSync else { return }
        do throws(USBStorageError) {
            _ = try c.scsiCommand(dev, st, scsiSynchronizeCache10(), dataIn: false, length: 0)
        } catch {
            if case .failed(let s) = error, s?.key == SCSISenseKey.illegalRequest {
                st.canSync = false // no write cache to flush
                xhciLogEvent("\(name): SYNCHRONIZE CACHE not supported; flush is a no-op")
                return
            }
            ioErrors &+= 1
            throw .io
        }
    }
}

/// sda, sdb, ...: the first name no block device has and no mounted
/// volume still uses (a disk unplugged while mounted keeps its name).
func usbDiskName() -> String {
    var used: [String] = blockDevices.map { $0.name }
    for m in vfs.mounts { if let v = m.volume { used.append(v.device.name) } }
    for l in UInt8(0x61)...UInt8(0x7A) {
        let n = "sd" + String(decoding: [l], as: UTF8.self)
        if !used.contains(n) { return n }
    }
    return "sd?"
}

/// The device is going away: its disk's I/O fails from now on, and it
/// leaves `disks`. A mount on it stays until `umount`.
func usbStorageDetach(_ dev: USBDevice) {
    guard let st = dev.storage, let disk = st.disk else { return }
    disk.gone = true
    st.disk = nil
    let flags = Machine.irqSave()
    blockDevices.removeAll(where: { $0 === disk })
    Machine.irqRestore(flags)
    if let at = mountPath(of: disk, in: vfs) {
        xhciLogEvent("\(disk.name): removed while mounted at \(at); I/O fails until umount")
        print("\(disk.name): USB disk removed while mounted at \(at) (umount it)")
    } else {
        xhciLogEvent("\(disk.name): removed")
        print("\(disk.name): USB disk removed")
    }
}

extension XHCIController {
    // MARK: Bulk transfers

    /// One bulk transfer of `length` bytes at physical `buffer` (IN or OUT
    /// by the endpoint), synchronously. Returns the bytes transferred (an
    /// IN may be short). Throws the completion code (the endpoint already
    /// recovered: Reset Endpoint after a halting error, Stop Endpoint after
    /// a timeout, then Set TR Dequeue Pointer), `.timeout`, or `.badDevice`
    /// for a device that is gone (`dev.connected` then false).
    func bulkTransfer(_ dev: USBDevice, _ ep: USBBulkEndpoint, buffer: UInt, length: Int,
                      ticksAllowed: UInt64 = 5 * timerHz) throws(USBError) -> Int {
        guard running, dev.connected, !dev.released, length > 0, length <= usbBulkMaxTransfer else { throw .badDevice }
        // Pieces that don't cross a 64 KiB boundary (xHCI 4.11.7.1).
        var lengths: [Int] = []
        var addr = UInt64(buffer), left = length
        while left > 0 {
            let n = min(left, 0x10000 - Int(addr & 0xFFFF))
            lengths.append(n)
            left -= n
            addr += UInt64(n)
        }
        let mps = max(1, ep.descriptor.maxPacketSize)
        var trbs: [XHCITRB] = []
        addr = UInt64(buffer)
        var sent = 0
        for (i, n) in lengths.enumerated() {
            sent += n
            let last = i == lengths.count - 1
            trbs.append(XHCITRB.normal(buffer: addr, length: n, tdSize: last ? 0 : (length - sent + mps - 1) / mps,
                                       ioc: last, isp: ep.isIn, chain: !last))
            addr += UInt64(n)
        }
        guard let td = ep.ring.enqueueTD(trbs), let firstIndex = ep.ring.memory.index(ofPhysical: td.first) else {
            throw .resource
        }
        bulk = USBBulkWait()
        bulk.slot = dev.slot
        bulk.dci = ep.dci
        bulk.firstIndex = firstIndex
        bulk.lastTRB = td.last
        ringDoorbell(Int(dev.slot), UInt32(ep.dci))
        var gone = false
        let finished = wait("bulk transfer slot \(dev.slot) ep \(ep.dci) (\(length) bytes)", ticksAllowed: ticksAllowed) {
            drainEvents()
            if bulk.done { return true }
            if !rootPortConnected(dev.port) { gone = true; return true }
            return false
        }
        let result = bulk
        bulk = USBBulkWait()
        if gone && !result.done {
            dev.connected = false
            throw .badDevice
        }
        guard finished else {
            ep.errors &+= 1
            recoverEndpoint(dev, dci: ep.dci, halted: false)
            throw .timeout
        }
        // A short packet (or an error) ended the TD before its last TRB:
        // the controller skips the rest, so they are freed here.
        if ep.ring.isInFlight(td.last) {
            _ = ep.ring.complete(trbPhysical: td.last)
            ep.skippedLast = td.last
        }
        if let e = xhciCompletionError(result.code), e != .shortPacket {
            ep.errors &+= 1
            if e == .stall { ep.stalls += 1 }
            recoverEndpoint(dev, dci: ep.dci, halted: usbErrorHaltsEndpoint(e))
            throw e
        }
        // Bytes: every piece before the one the event names, plus that
        // one's share (its length less the residual).
        var got = length
        if let idx = ep.ring.memory.index(ofPhysical: result.eventTRB) {
            let k = (idx - firstIndex + ep.ring.capacity) % ep.ring.capacity
            if k < lengths.count {
                got = 0
                for j in 0..<k { got += lengths[j] }
                got += max(0, lengths[k] - Int(min(result.residual, UInt32(lengths[k]))))
            }
        }
        ep.transfers &+= 1
        ep.bytes &+= UInt64(got)
        return got
    }

    /// A Transfer Event on a bulk endpoint: frees the ring up to it; the
    /// synchronous transfer's last TRB, a short packet or an error ends
    /// the wait. False if it isn't a bulk endpoint's.
    func handleBulkEvent(_ x: XHCITransferEvent) -> Bool {
        guard let dev = device(x.slot), !dev.released, !dev.bulkEndpoints.isEmpty,
              let ep = dev.bulkEndpoints.first(where: { $0.dci == x.endpoint }) else { return false }
        guard ep.ring.complete(trbPhysical: x.trbPointer) else {
            return x.trbPointer == ep.skippedLast // the late end of a TD a short packet finished
        }
        guard bulk.slot == x.slot, bulk.dci == x.endpoint, !bulk.done else { return true }
        let err = xhciCompletionError(x.code)
        if x.trbPointer == bulk.lastTRB || err != nil {
            bulk.done = true
            bulk.code = x.code
            bulk.eventTRB = x.trbPointer
            bulk.residual = x.residual
        }
        return true
    }

    // MARK: Bulk-Only Transport

    /// CLEAR_FEATURE(ENDPOINT_HALT) to the device (the xHCI side was reset
    /// by bulkTransfer's recovery).
    func clearBulkHalt(_ dev: USBDevice, _ ep: USBBulkEndpoint) {
        do throws(USBError) {
            _ = try controlTransfer(dev, usbReqClearHalt(endpointAddress: ep.descriptor.address))
        } catch {
            xhciLogEvent("slot \(dev.slot) endpoint 0x\(hexDigits(UInt64(ep.descriptor.address), 2)): clear halt: \(usbErrorName(error))")
        }
    }

    /// BOT reset recovery (BOT 5.3.4): Bulk-Only Mass Storage Reset, then
    /// clear the halt on bulk IN and bulk OUT. The xHCI endpoints are
    /// stopped and their rings restarted so nothing old is left queued.
    func storageResetRecovery(_ dev: USBDevice, _ st: USBStorage, _ why: String) {
        guard dev.connected, !dev.released else { return }
        st.resets += 1
        xhciLogEvent("slot \(dev.slot) mass storage: reset recovery (\(why))")
        do throws(USBError) {
            _ = try controlTransfer(dev, usbReqBOTReset(interface: st.interfaceNumber))
        } catch {
            xhciLogEvent("slot \(dev.slot) mass storage: Bulk-Only reset: \(usbErrorName(error))")
            if !dev.connected { return }
        }
        for ep in [st.bulkIn, st.bulkOut] {
            if ep.ring.inFlight > 0 { recoverEndpoint(dev, dci: ep.dci, halted: false) }
            clearBulkHalt(dev, ep)
        }
    }

    /// One BOT command: CBW, the data stage (`length` bytes of the data
    /// buffer, IN or OUT), CSW. Returns the CSW (passed or failed);
    /// throws after the recovery the BOT spec asks for.
    func botCommand(_ dev: USBDevice, _ st: USBStorage, _ cdb: [UInt8], dataIn: Bool,
                    length: Int) throws(USBStorageError) -> USBBOTStatus {
        guard dev.connected, !dev.released, length <= st.dataBytes else { throw .gone }
        st.tag &+= 1
        let tag = st.tag
        st.commands &+= 1
        guard let cbw = USBBOTCommand(tag: tag, dataLength: UInt32(length), directionIn: dataIn, lun: 0, cdb: cdb).encode() else {
            throw .badResponse
        }
        let io = pmm.identity(st.ioPhys)
        for (i, b) in cbw.enumerated() { io.storeBytes(of: b, toByteOffset: i, as: UInt8.self) }
        func lost(_ e: USBError) -> USBStorageError {
            if !dev.connected || dev.released { return .gone }
            return .transport(e)
        }
        do throws(USBError) {
            _ = try bulkTransfer(dev, st.bulkOut, buffer: st.ioPhys, length: USBBOT.cbwLength, ticksAllowed: 2 * timerHz)
        } catch {
            let e = lost(error)
            if e != .gone { storageResetRecovery(dev, st, "CBW: \(usbErrorName(error))") }
            throw e
        }
        if length > 0 {
            let ep = dataIn ? st.bulkIn : st.bulkOut
            do throws(USBError) {
                _ = try bulkTransfer(dev, ep, buffer: st.dataPhys, length: length)
            } catch {
                if error == .stall {
                    clearBulkHalt(dev, ep) // then the CSW says what happened
                } else {
                    let e = lost(error)
                    if e != .gone { storageResetRecovery(dev, st, "data: \(usbErrorName(error))") }
                    throw e
                }
            }
        }
        let cswAt = st.ioPhys + 512
        var csw: [UInt8] = []
        var attempt = 0
        while true {
            do throws(USBError) {
                let n = try bulkTransfer(dev, st.bulkIn, buffer: cswAt, length: USBBOT.cswLength, ticksAllowed: 2 * timerHz)
                let p = UnsafeRawPointer(pmm.identity(cswAt))
                csw = [UInt8](repeating: 0, count: n)
                for i in 0..<n { csw[i] = p.load(fromByteOffset: i, as: UInt8.self) }
                break
            } catch {
                if error == .stall && attempt == 0 { // BOT 6.7.2: clear the halt, read the CSW again
                    attempt += 1
                    clearBulkHalt(dev, st.bulkIn)
                    continue
                }
                let e = lost(error)
                if e != .gone { storageResetRecovery(dev, st, "CSW: \(usbErrorName(error))") }
                throw e
            }
        }
        do throws(USBBOTError) {
            return try usbBOTDecodeStatus(csw, expectedTag: tag, dataLength: UInt32(length))
        } catch {
            storageResetRecovery(dev, st, usbBOTErrorName(error))
            throw .protocolError(error)
        }
    }

    /// A SCSI command; returns the data bytes the device moved (length
    /// less the residue). CSW status 1 → REQUEST SENSE, thrown as
    /// `.failed(sense)`.
    @discardableResult
    func scsiCommand(_ dev: USBDevice, _ st: USBStorage, _ cdb: [UInt8], dataIn: Bool,
                     length: Int) throws(USBStorageError) -> Int {
        let s = try botCommand(dev, st, cdb, dataIn: dataIn, length: length)
        if s.passed { return length - Int(s.residue) }
        st.failed &+= 1
        var sense: SCSISense? = nil
        if let r = try? botCommand(dev, st, scsiRequestSense(), dataIn: true, length: 18), r.passed {
            let n = 18 - Int(r.residue)
            let p = UnsafeRawPointer(pmm.identity(st.dataPhys))
            var b = [UInt8](repeating: 0, count: max(0, n))
            for i in 0..<b.count { b[i] = p.load(fromByteOffset: i, as: UInt8.self) }
            sense = try? scsiParseSense(b)
        }
        st.lastSense = sense
        throw .failed(sense)
    }

    /// A data-IN command's bytes (copied out of the data buffer).
    func scsiIn(_ dev: USBDevice, _ st: USBStorage, _ cdb: [UInt8], _ length: Int) throws(USBStorageError) -> [UInt8] {
        let n = try scsiCommand(dev, st, cdb, dataIn: true, length: length)
        let p = UnsafeRawPointer(pmm.identity(st.dataPhys))
        var b = [UInt8](repeating: 0, count: max(0, min(n, length)))
        for i in 0..<b.count { b[i] = p.load(fromByteOffset: i, as: UInt8.self) }
        return b
    }

    /// READ(10) into, or WRITE(10) from, the data buffer: `count` sectors
    /// at `lba`. A unit attention (medium changed, reset) is retried once.
    func storageTransfer(_ dev: USBDevice, _ st: USBStorage, write: Bool, lba: UInt64, count: Int) throws(USBStorageError) {
        guard count > 0, count <= st.dataSectors, lba + UInt64(count) <= 1 << 32 else { throw .badResponse }
        let cdb = write ? scsiWrite10(lba: UInt32(lba), blocks: UInt16(count)) : scsiRead10(lba: UInt32(lba), blocks: UInt16(count))
        var attempt = 0
        while true {
            do throws(USBStorageError) {
                let moved = try scsiCommand(dev, st, cdb, dataIn: !write, length: count * sectorSize)
                guard moved == count * sectorSize else { throw USBStorageError.badResponse }
                return
            } catch {
                if case .failed(let s) = error, s?.key == SCSISenseKey.unitAttention, attempt == 0 {
                    attempt += 1
                    continue
                }
                xhciLogEvent("slot \(dev.slot) mass storage: \(write ? "WRITE" : "READ")(10) \(count) at \(lba): \(usbStorageErrorName(error))")
                throw error
            }
        }
    }

    /// TEST UNIT READY until it passes: UNIT ATTENTION (power-on, reset,
    /// medium changed) is retried at once, NOT READY after 100 ms; at most
    /// 30 tries.
    func storageWaitReady(_ dev: USBDevice, _ st: USBStorage) throws(USBStorageError) {
        var last = USBStorageError.badResponse
        for _ in 0..<30 {
            do throws(USBStorageError) {
                try scsiCommand(dev, st, scsiTestUnitReady(), dataIn: false, length: 0)
                return
            } catch {
                last = error
                guard case .failed(let s) = error, let k = s?.key else { throw error }
                if k == SCSISenseKey.unitAttention {
                    xhciLogEvent("slot \(dev.slot) mass storage: TEST UNIT READY: \(scsiSenseName(s)), retrying")
                    continue
                }
                guard k == SCSISenseKey.notReady else { throw error }
                let start = ticks
                _ = wait("unit ready", ticksAllowed: timerHz) { ticks &- start >= timerHz / 10 }
            }
        }
        throw last
    }

    /// USB8: a Bulk-Only SCSI interface becomes a USB disk (sda, ...):
    /// its buffers, GET MAX LUN, INQUIRY, TEST UNIT READY, READ CAPACITY(10),
    /// then the BlockDevice. Anything that fails is logged and the device
    /// stays configured without a disk.
    func attachStorage(_ dev: USBDevice) {
        guard dev.storage == nil, let cfg = dev.configuration,
              let iface = cfg.defaultInterfaces.first(where: { usbStorageInterface($0.descriptor) }) else { return }
        let n = iface.descriptor.interfaceNumber
        guard let bin = dev.bulkEndpoints.first(where: { $0.interfaceNumber == n && $0.isIn }),
              let bout = dev.bulkEndpoints.first(where: { $0.interfaceNumber == n && !$0.isIn }) else {
            xhciLogEvent("slot \(dev.slot) interface \(n): mass storage without bulk IN and OUT endpoints")
            return
        }
        guard let io = dmaFrames(1, "BOT wrappers") else { return }
        guard let data = dmaFrames(usbStorageDataFrames, "BOT data buffer") else { pmm.free(io, count: 1); return }
        dev.classFrames.append((phys: io, count: 1))
        dev.classFrames.append((phys: data, count: usbStorageDataFrames))
        let st = USBStorage(interface: n, bulkIn: bin, bulkOut: bout, ioPhys: io, dataPhys: data)
        dev.storage = st
        // GET MAX LUN: a stall means one LUN (BOT 3.2). LUN 0 is used.
        if let b = try? controlTransfer(dev, usbReqBOTGetMaxLUN(interface: n)), b.count == 1 { st.maxLUN = min(b[0], 15) }
        let inq: SCSIInquiry, cap: SCSICapacity
        do throws(USBStorageError) {
            let ib = try scsiIn(dev, st, scsiInquiry(), 36)
            do throws(SCSIError) { inq = try scsiParseInquiry(ib) } catch { throw USBStorageError.badResponse }
            st.inquiry = inq
            try storageWaitReady(dev, st)
            let cb = try scsiIn(dev, st, scsiReadCapacity10(), 8)
            do throws(SCSIError) { cap = try scsiParseReadCapacity10(cb) } catch { throw USBStorageError.badResponse }
            st.capacity = cap
        } catch {
            st.problem = usbStorageErrorName(error)
            xhciLogEvent("slot \(dev.slot) mass storage: \(st.problem); no disk")
            return
        }
        let what = "'\(inq.vendor) \(inq.product) \(inq.revision)'"
        guard inq.deviceType == 0 && inq.qualifier == 0 else {
            st.problem = "SCSI device type \(inq.deviceType) (not a disk)"
            xhciLogEvent("slot \(dev.slot) mass storage \(what): \(st.problem)")
            return
        }
        guard cap.blockSize == UInt32(sectorSize) else {
            st.problem = "\(cap.blockSize)-byte blocks (only 512 supported)"
            xhciLogEvent("slot \(dev.slot) mass storage \(what): \(st.problem)")
            return
        }
        // READ(10) addresses 2^32 blocks (2 TiB): a bigger disk is cut there.
        let sectors = min(cap.blockCount, 1 << 32)
        let disk = USBDisk(name: usbDiskName(), sectors: sectors, slot: dev.slot, deviceID: dev.id)
        st.disk = disk
        let flags = Machine.irqSave()
        blockDevices.append(disk)
        Machine.irqRestore(flags)
        let line = "\(disk.name): USB mass storage at port \(dev.location) (slot \(dev.slot)), \(what), "
            + "\(sectors) sectors (\(disk.byteCount >> 20) MiB)" + (st.maxLUN > 0 ? ", \(Int(st.maxLUN) + 1) LUNs (LUN 0 used)" : "")
        xhciLogEvent(line)
        print(line)
    }

    /// `lsusb`: the storage driver's line for a device, if it has one.
    func storageLines(_ dev: USBDevice) -> [String] {
        guard let st = dev.storage else { return [] }
        var l = "  mass storage: "
        if let d = st.disk { l += "\(d.name), \(d.sectorCount) sectors of \(sectorSize), read \(d.sectorsRead), written \(d.sectorsWritten)" }
        else { l += "no disk (\(st.problem.isEmpty ? "detached" : st.problem))" }
        if let i = st.inquiry { l += ", '\(i.vendor) \(i.product) \(i.revision)'" + (i.removable ? " removable" : "") }
        l += "; commands \(st.commands), failed \(st.failed), resets \(st.resets)"
        if let s = st.lastSense { l += ", last sense \(scsiSenseName(s))" }
        var e = "  bulk:"
        for ep in [st.bulkIn, st.bulkOut] {
            e += " 0x\(hexDigits(UInt64(ep.descriptor.address), 2)) \(ep.transfers) transfers \(ep.bytes) bytes, errors \(ep.errors), stalls \(ep.stalls);"
        }
        return [l, String(e.dropLast())]
    }
}
