// The Limine boot protocol (base revision 4): the structures Wiffer uses, with
// the layout of Limine's limine.h (Swift lays stored properties out in
// declaration order at natural alignment, which is C's layout for these), and
// the requests the bootloader scans the image for. Only what the kernel asks
// for is here; the protocol is at https://github.com/limine-bootloader/limine
// (PROTOCOL.md). Replaces limine.h and boot.c's request tables (SH1).

typealias LimineID = (UInt64, UInt64, UInt64, UInt64)

let LIMINE_FRAMEBUFFER_RGB = 1
let LIMINE_MEMMAP_USABLE = 0
let LIMINE_MP_RESPONSE_X86_64_X2APIC = 1
let LIMINE_MP_REQUEST_X86_64_X2APIC: UInt64 = 1

struct limine_uuid {
    var a: UInt32
    var b: UInt16
    var c: UInt16
    var d: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
}

struct limine_file {
    var revision: UInt64
    var address: UnsafeMutableRawPointer?
    var size: UInt64
    var path: UnsafeMutablePointer<CChar>?
    var string: UnsafeMutablePointer<CChar>?
    var media_type: UInt32
    var unused: UInt32
    var tftp_ipv4: (UInt8, UInt8, UInt8, UInt8)
    var tftp_port: UInt32
    var partition_index: UInt32
    var mbr_disk_id: UInt32
    var gpt_disk_uuid: limine_uuid
    var gpt_part_uuid: limine_uuid
    var part_uuid: limine_uuid
}

struct limine_executable_cmdline_response {
    var revision: UInt64
    var cmdline: UnsafeMutablePointer<CChar>?
}

struct limine_hhdm_response {
    var revision: UInt64
    var offset: UInt64
}

struct limine_framebuffer {
    var address: UnsafeMutableRawPointer?
    var width: UInt64
    var height: UInt64
    var pitch: UInt64
    var bpp: UInt16
    var memory_model: UInt8
    var red_mask_size: UInt8
    var red_mask_shift: UInt8
    var green_mask_size: UInt8
    var green_mask_shift: UInt8
    var blue_mask_size: UInt8
    var blue_mask_shift: UInt8
    var unused: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
    var edid_size: UInt64
    var edid: UnsafeMutableRawPointer?
    // Response revision 1
    var mode_count: UInt64
    var modes: UnsafeMutableRawPointer?
    // Response revision 2
    var upright_rotation: UInt64
}

struct limine_framebuffer_response {
    var revision: UInt64
    var framebuffer_count: UInt64
    var framebuffers: UnsafeMutablePointer<UnsafeMutablePointer<limine_framebuffer>?>!
}

struct limine_mp_info {
    var processor_id: UInt32
    var lapic_id: UInt32
    var reserved: UInt64
    var goto_address: (@convention(c) (UnsafeMutableRawPointer?) -> Void)?
    var extra_argument: UInt64
}

struct limine_mp_response {
    var revision: UInt64
    var flags: UInt32
    var bsp_lapic_id: UInt32
    var cpu_count: UInt64
    var cpus: UnsafeMutablePointer<UnsafeMutablePointer<limine_mp_info>?>!
}

struct limine_memmap_entry {
    var base: UInt64
    var length: UInt64
    var type: UInt64
}

struct limine_memmap_response {
    var revision: UInt64
    var entry_count: UInt64
    var entries: UnsafeMutablePointer<UnsafeMutablePointer<limine_memmap_entry>?>!
}

struct limine_executable_file_response {
    var revision: UInt64
    var executable_file: UnsafeMutablePointer<limine_file>?
}

struct limine_rsdp_response {
    var revision: UInt64
    /// In the HHDM or physical, depending on the base revision.
    var address: UInt64
}

struct limine_module_response {
    var revision: UInt64
    var module_count: UInt64
    var modules: UnsafeMutablePointer<UnsafeMutablePointer<limine_file>?>!
}

// ---- Requests --------------------------------------------------------------
// Each is `id[4], revision, response` (+ fields), placed in .limine_requests
// between the start and end markers (linker.ld keeps those sections and
// orders them). The bootloader fills `response`.

// A request is plain words: id[4], revision, response (zero until the
// bootloader fills it; read through `limineResponse`), and for MP, flags.
// (Plain integer tuples because @section globals must be literal-initialised.)

typealias LimineRequest = (UInt64, UInt64, UInt64, UInt64, UInt64, UInt64)
typealias LimineMPRequest = (UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64)

// Constant-initialised globals in their own sections. `@used` keeps the
// symbols (build.sh drops @llvm.used, so each one is also referenced from
// `limineKeepRequests`).

@section(".limine_requests_start") @used
private var limineStartMarker: (UInt64, UInt64, UInt64, UInt64) =
    (0xf6b8f4b39de7d1ae, 0xfab91a6940fcb9cf, 0x785c6ed015d3e316, 0x181e920a7852b9d9)

/// Base revision 4: Limine zeroes the third word if it supports it.
@section(".limine_requests") @used
private var limine_base_revision: (UInt64, UInt64, UInt64) = (0xf9562b2d5c95a6c8, 0x6a7b384944536bdc, 4)

@section(".limine_requests") @used
private var framebufferStorage: LimineRequest = (0xc7b1dd30df4c8b88, 0x0a82e883a194f07b, 0x9d5827dcd881dd75, 0xa3148604f6fab11b, 0, 0)

@section(".limine_requests") @used
private var memmapStorage: LimineRequest = (0xc7b1dd30df4c8b88, 0x0a82e883a194f07b, 0x67cf3d9d378a806f, 0xe304acdfc50c3c62, 0, 0)

@section(".limine_requests") @used
private var hhdmStorage: LimineRequest = (0xc7b1dd30df4c8b88, 0x0a82e883a194f07b, 0x48dcf1cb8ad2b852, 0x63984e959a98244b, 0, 0)

/// Phase M: the rootfs.tar module (limine.conf module_path), parsed by ustar.swift.
/// (Request revision 1 adds internal modules; revision 0 is the 5-word form.)
@section(".limine_requests") @used
private var moduleStorage: LimineRequest = (0xc7b1dd30df4c8b88, 0x0a82e883a194f07b, 0x3e7e279702be32af, 0xca1c4f3bd1280cee, 0, 0)

/// Phase L: the kernel command line (limine.conf `cmdline:`), e.g. `nodesktop`.
@section(".limine_requests") @used
private var cmdlineStorage: LimineRequest = (0xc7b1dd30df4c8b88, 0x0a82e883a194f07b, 0x4b161536e598651e, 0xb390ad4a2f1f303a, 0, 0)

/// Phase R: SMP. Ask for x2APIC (APs are started in x2APIC mode).
@section(".limine_requests") @used
private var mpStorage: LimineMPRequest = (0xc7b1dd30df4c8b88, 0x0a82e883a194f07b, 0x95a67b819a1b857e, 0xa0b61b723b6a73e0, 0, 0, 1) // flags: LIMINE_MP_REQUEST_X86_64_X2APIC

/// SH12: the kernel's own file (`wbuild install` asks which kernel is running).
@section(".limine_requests") @used
private var kernelFileStorage: LimineRequest = (0xc7b1dd30df4c8b88, 0x0a82e883a194f07b, 0xad97e90e83f1ed67, 0x31eb5d1c5ff23b69, 0, 0)

/// SH12: the ACPI tables, for the reset register (reboot.swift).
@section(".limine_requests") @used
private var rsdpStorage: LimineRequest = (0xc7b1dd30df4c8b88, 0x0a82e883a194f07b, 0xc5e77b6b397e7b43, 0x27637845accdcf3c, 0, 0)

@section(".limine_requests_end") @used
private var limineEndMarker: (UInt64, UInt64) = (0xadc0e0531bb10d03, 0x9572709f31764c62)

/// Limine zeroes the base revision's third word if it supports revision 4.
/// (A volatile load: the bootloader writes it, which the compiler can't see.)
func limineBaseRevisionSupported() -> Bool {
    withUnsafeMutablePointer(to: &limine_base_revision) { Machine.mmioRead64(UnsafeRawPointer($0) + 16) == 0 }
}

/// A request's response, read once through a volatile load: the bootloader
/// writes `response` before the kernel runs, which the compiler cannot see,
/// so a plain load of this never-stored global could be folded to nil.
struct LimineResponse<Response> {
    let response: UnsafeMutablePointer<Response>?
}

private func limineResponse<Response, Storage>(_ request: inout Storage, as: Response.Type) -> LimineResponse<Response> {
    withUnsafeMutablePointer(to: &request) {
        // id[4], revision, then the response pointer: byte offset 40.
        LimineResponse(response: UnsafeMutablePointer<Response>(bitPattern: UInt(
            Machine.mmioRead64(UnsafeRawPointer($0) + 40))))
    }
}

var framebuffer_request: LimineResponse<limine_framebuffer_response> {
    limineResponse(&framebufferStorage, as: limine_framebuffer_response.self)
}
var memmap_request: LimineResponse<limine_memmap_response> {
    limineResponse(&memmapStorage, as: limine_memmap_response.self)
}
var hhdm_request: LimineResponse<limine_hhdm_response> {
    limineResponse(&hhdmStorage, as: limine_hhdm_response.self)
}
var module_request: LimineResponse<limine_module_response> {
    limineResponse(&moduleStorage, as: limine_module_response.self)
}
var cmdline_request: LimineResponse<limine_executable_cmdline_response> {
    limineResponse(&cmdlineStorage, as: limine_executable_cmdline_response.self)
}
var mp_request: LimineResponse<limine_mp_response> {
    limineResponse(&mpStorage, as: limine_mp_response.self)
}

var kernel_file_request: LimineResponse<limine_executable_file_response> {
    limineResponse(&kernelFileStorage, as: limine_executable_file_response.self)
}
var rsdp_request: LimineResponse<limine_rsdp_response> {
    limineResponse(&rsdpStorage, as: limine_rsdp_response.self)
}

/// Reference every request object and the markers once with a volatile load
/// (kernelMain calls this), so they survive link-time dead-code removal.
func limineKeepRequests() {
    withUnsafeMutablePointer(to: &limineStartMarker) { _ = Machine.mmioRead64(UnsafeRawPointer($0)) }
    withUnsafeMutablePointer(to: &limineEndMarker) { _ = Machine.mmioRead64(UnsafeRawPointer($0)) }
    _ = limineBaseRevisionSupported()
    _ = framebuffer_request; _ = memmap_request; _ = hhdm_request
    _ = module_request; _ = cmdline_request; _ = mp_request
    _ = kernel_file_request; _ = rsdp_request
}

/// Start a Limine AP: set its extra_argument, then (last, atomically: the AP
/// spins on this word) its goto_address.
func mp_start(_ info: UnsafeMutablePointer<limine_mp_info>, _ arg: UInt64,
              _ entry: @convention(c) (UnsafeMutableRawPointer?) -> Void) {
    info.pointee.extra_argument = arg
    withUnsafeMutablePointer(to: &info.pointee.goto_address) {
        Machine.atomicStore64(UnsafeMutableRawPointer($0).assumingMemoryBound(to: UInt64.self),
                              UInt64(UInt(bitPattern: unsafeBitCast(entry, to: Int.self))))
    }
}
