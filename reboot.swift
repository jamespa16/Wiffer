// SH12: resetting the machine. The disks are synced and kept locked, so no
// filesystem operation is under way when the reset comes. Then, each one if
// the one before did nothing: the ACPI reset register (FADT), the keyboard
// controller's reset line, and a triple fault.
//
// What programs hold unwritten (a file's changes go to disk when it is
// closed) is lost, as in a power cut.

enum RebootMethod: Int {
    case acpi, keyboard, fault

    init?(_ word: Substring) {
        switch word {
        case "acpi": self = .acpi
        case "kbd": self = .keyboard
        case "fault": self = .fault
        default: return nil
        }
    }
}

/// `first`: where to start in the list (the others are there for testing).
/// CPU 0, from a task.
func reboot(_ first: RebootMethod = .acpi) -> Never {
    diskOperationLock.acquire() // never released
    for problem in vfs.syncDisks() { print("reboot: sync: " + problem) }
    let register = first == .acpi ? acpiResetRegister() : nil
    print("reboot: disks synced")
    if let r = register {
        print("reboot: ACPI reset register, \(r.space == .io ? "port" : r.space == .memory ? "memory" : "PCI") \(hex(r.address))")
        consoleFlush()
        Machine.cli()
        r.write()
        rebootPause()
    }
    Machine.cli()
    if first != .fault {
        puts("reboot: keyboard controller\n")
        var tries = 0
        while Machine.inb(0x64) & 0x02 != 0 && tries < 100_000 { tries += 1; Machine.ioWait() }
        Machine.outb(0x64, 0xFE)
        rebootPause()
    }
    puts("reboot: triple fault\n")
    var none = descriptor_ptr(limit: 0, base: 0)
    Machine.lidt(&none)
    fault_invalid_opcode()
    hcf()
}

/// Give a reset a tenth of a second or more (port 0x80: about 1 us each).
private func rebootPause() { for _ in 0..<100_000 { Machine.ioWait() } }

// MARK: ACPI

/// The FADT's reset register: write `value` there.
struct ACPIResetRegister: Equatable {
    enum Space: Equatable { case memory, io, pci }
    var space: Space
    var address: UInt64
    var value: UInt8

    func write() {
        switch space {
        case .io: Machine.outb(UInt16(truncatingIfNeeded: address), value)
        case .memory:
            guard let p = mapMMIO(UInt(address), 1) else { return }
            Machine.mmioWrite8(p, value)
        case .pci: // bus 0: device in bits 32-47, function 16-31, offset 0-15
            let device = UInt8(truncatingIfNeeded: address >> 32), function = UInt8(truncatingIfNeeded: address >> 16)
            let offset = UInt8(truncatingIfNeeded: address)
            let shift = UInt32(offset & 3) * 8
            let old = pciRead32(0, device, function, offset & 0xFC)
            pciWrite32(0, device, function, offset & 0xFC, old & ~(0xFF << shift) | UInt32(value) << shift)
        }
    }
}

let acpiMaxTable = 1 << 20

/// Do the bytes add up to 0, as every ACPI table's must?
func acpiSumOK(_ b: some Sequence<UInt8>) -> Bool {
    var sum: UInt8 = 0
    for x in b { sum &+= x }
    return sum == 0
}

/// The root table's physical address and its entries' size, from the RSDP's
/// 36 bytes (only the first 20 count in revision 0).
func acpiRoot(_ b: [UInt8]) -> (address: UInt64, entry: Int)? {
    guard b.count >= 36, Array(b[0..<8]) == Array("RSD PTR ".utf8), acpiSumOK(b[0..<20]) else { return nil }
    if b[15] >= 2, acpiSumOK(b[0..<36]) {
        let xsdt = UInt64(b.le32(24)) | UInt64(b.le32(28)) << 32
        if xsdt != 0 { return (xsdt, 8) }
    }
    let rsdt = UInt64(b.le32(16))
    return rsdt != 0 ? (rsdt, 4) : nil
}

/// The tables a whole RSDT (4-byte entries) or XSDT (8) names.
func acpiEntries(_ b: [UInt8], entry: Int) -> [UInt64] {
    guard b.count >= 36, acpiSumOK(b), entry == 4 || entry == 8 else { return [] }
    var out: [UInt64] = []
    var at = 36
    while at + entry <= b.count, out.count < 256 {
        out.append(UInt64(b.le32(at)) | (entry == 8 ? UInt64(b.le32(at + 4)) << 32 : 0))
        at += entry
    }
    return out
}

/// The reset register of a whole FADT, if it says there is one we can write.
func acpiReset(_ b: [UInt8]) -> ACPIResetRegister? {
    guard b.count >= 129, Array(b[0..<4]) == Array("FACP".utf8), acpiSumOK(b), b.le32(112) & 1 << 10 != 0 else { return nil }
    let address = UInt64(b.le32(120)) | UInt64(b.le32(124)) << 32, value = b[128]
    switch b[116] {
    case 0: return address != 0 && address < 1 << 46 ? ACPIResetRegister(space: .memory, address: address, value: value) : nil
    case 1: return address != 0 && address <= 0xFFFF ? ACPIResetRegister(space: .io, address: address, value: value) : nil
    case 2:
        guard address >> 48 == 0, address >> 32 & 0xFFFF < 32, address >> 16 & 0xFFFF < 8, address & 0xFFFF < 256 else { return nil }
        return ACPIResetRegister(space: .pci, address: address, value: value)
    default: return nil
    }
}

/// `count` bytes of physical memory (mapped for good, which is why this runs
/// only at a reboot and once in the selftest).
private func acpiBytes(_ address: UInt64, _ count: Int) -> [UInt8]? {
    guard address != 0, address < 1 << 46, count > 0, count <= acpiMaxTable, let p = mapMMIO(UInt(address), count) else { return nil }
    var out = [UInt8](repeating: 0, count: count)
    for i in 0..<count { out[i] = Machine.mmioRead8(p + i) }
    return out
}

private func acpiTable(_ address: UInt64, named name: StaticString?) -> [UInt8]? {
    guard let head = acpiBytes(address, 8) else { return nil }
    if let name { for i in 0..<4 where head[i] != name.utf8Start[i] { return nil } }
    let size = Int(head.le32(4))
    return size >= 36 ? acpiBytes(address, size) : nil
}

func acpiResetRegister() -> ACPIResetRegister? {
    guard var address = rsdp_request.response?.pointee.address, address != 0 else { return nil }
    if address >= UInt64(pmm.hhdmOffset) { address -= UInt64(pmm.hhdmOffset) }
    guard let rsdp = acpiBytes(address, 36), let root = acpiRoot(rsdp), let list = acpiTable(root.address, named: nil) else { return nil }
    for table in acpiEntries(list, entry: root.entry) {
        if let fadt = acpiTable(table, named: "FACP") { return acpiReset(fadt) }
    }
    return nil
}

// MARK: Selftests

func rebootTests(_ t: inout SelfTest) {
    /// `b` with byte `at` set so that the first `count` add up to 0.
    func summed(_ b: [UInt8], _ at: Int, _ count: Int) -> [UInt8] {
        var out = b
        out[at] = 0
        var sum: UInt8 = 0
        for i in 0..<count { sum &+= out[i] }
        out[at] = 0 &- sum
        return out
    }
    func fadt(_ space: UInt8, _ address: UInt64, flags: UInt32 = 1 << 10, count: Int = 244) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: count)
        b.put(0, Array("FACP".utf8))
        b.put32(112, flags)
        if count >= 129 {
            b[116] = space
            b.put32(120, UInt32(truncatingIfNeeded: address))
            b.put32(124, UInt32(truncatingIfNeeded: address >> 32))
            b[128] = 0x0F
        }
        return summed(b, 9, count)
    }
    t.check("acpi: reset register in I/O, memory and PCI space",
            acpiReset(fadt(1, 0xCF9)) == ACPIResetRegister(space: .io, address: 0xCF9, value: 0x0F)
            && acpiReset(fadt(0, 0xFED0_0000))?.space == .memory && acpiReset(fadt(2, 0x1F_0003_00AC))?.space == .pci)
    var torn = fadt(1, 0xCF9)
    torn[200] = 1
    t.check("acpi: bad FADTs rejected", acpiReset(torn) == nil && acpiReset(fadt(1, 0xCF9, flags: 0)) == nil
            && acpiReset(fadt(1, 0xCF9, count: 116)) == nil && acpiReset(fadt(1, 0x1_0CF9)) == nil && acpiReset(fadt(0, 1 << 60)) == nil
            && acpiReset(fadt(2, 32 << 32)) == nil && acpiReset(fadt(9, 1)) == nil && acpiReset([]) == nil)
    var p = [UInt8](repeating: 0, count: 36)
    p.put(0, Array("RSD PTR ".utf8))
    p.put32(16, 0x1000)
    p.put32(24, 0x2000)
    let v1 = summed(p, 8, 20)
    p[15] = 2
    let v2 = summed(summed(p, 8, 20), 32, 36)
    t.check("acpi: RSDP revisions 0 and 2", acpiRoot(v1).map { $0.address == 0x1000 && $0.entry == 4 } == true
            && acpiRoot(v2).map { $0.address == 0x2000 && $0.entry == 8 } == true && acpiRoot(p) == nil && acpiRoot([1]) == nil)
    var list = [UInt8](repeating: 0, count: 36 + 13)
    list.put32(36, 0x3000)
    list.put32(44, 0x4000)
    t.check("acpi: root table entries", acpiEntries(summed(list, 9, 49), entry: 4) == [0x3000, 0, 0x4000]
            && acpiEntries(summed(list, 9, 49), entry: 8) == [0x3000] && acpiEntries(list, entry: 4).isEmpty)
    // q35's firmware (SeaBIOS and OVMF) describes port 0xCF9.
    t.check("acpi: this machine has a reset register", acpiResetRegister() != nil)
    // The kernel's own file: an ELF whose entry is in the kernel's half.
    let own = kernelFile()
    t.check("boot: the kernel's file is kept", own.map { $0.count > 64 && $0[0] == 0x7F && $0[1] == 0x45 && $0[31] == 0xFF } == true)
}
