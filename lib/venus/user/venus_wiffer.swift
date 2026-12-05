// lib/venus on Wiffer: VenusTransport over libwiffer's GPU fd (VK6 part 2).
// User programs only (lib/venus/USERSRCS): the rest of lib/venus stays
// host-testable without libwiffer.
//
//   let gpu = try GPU.open()                          // SysError ENODEV: no 3D virtio-gpu
//   let ctx = try VenusContext.open(transport: VenusWifferTransport(gpu))
//
// Kernel errors become VenusError.transport(errno). Shared memory blobs
// come back already mapped into the region (MAP_BLOB at create); mapBlob
// maps them into this process. The ring-head poll spins briefly, then
// yields.

final class VenusWifferTransport: VenusTransport {
    let gpu: GPU

    init(_ gpu: GPU) { self.gpu = gpu }

    private static func error(_ e: SysError) -> VenusError { .transport(Int32(truncatingIfNeeded: e.errno)) }

    func capset(id: UInt32, version: UInt32, maxBytes: Int) throws(VenusError) -> [UInt8] {
        do throws(SysError) { return try gpu.capset(id: id, version: version, maxBytes: maxBytes) } catch {
            if error.errno == Errno.ENOENT { throw .unsupportedHost(.noCapset) }
            throw VenusWifferTransport.error(error)
        }
    }

    func createContext(capsetID: UInt32, ringCount: UInt32) throws(VenusError) -> UInt32 {
        do throws(SysError) { return try gpu.createContext(capsetID: capsetID, ringCount: ringCount) } catch {
            throw VenusWifferTransport.error(error)
        }
    }

    func destroyContext(_ context: UInt32) { gpu.destroyContext(context) }

    func submit(context: UInt32, _ bytes: [UInt8], fenceRing: UInt32?) throws(VenusError) -> UInt64 {
        do throws(SysError) { return try gpu.submit(context: context, bytes, fenceRing: fenceRing) } catch {
            throw VenusWifferTransport.error(error)
        }
    }

    func createBlob(context: UInt32, memory: VenusBlobMemory, flags: VenusBlobFlags,
                    size: Int, blobID: UInt64) throws(VenusError) -> VenusBlob {
        do throws(SysError) {
            let b = try gpu.createBlob(context: context, memory: memory.rawValue, flags: flags.rawValue,
                                       size: size, blobID: blobID)
            return VenusBlob(handle: b.handle, resourceID: b.resourceID, size: b.size)
        } catch {
            throw VenusWifferTransport.error(error)
        }
    }

    func mapBlob(_ blob: VenusBlob) throws(VenusError) -> UnsafeMutableRawPointer {
        do throws(SysError) { return try gpu.mapBlob(blob.handle) } catch {
            throw VenusWifferTransport.error(error)
        }
    }

    func unmapBlob(_ blob: VenusBlob) { gpu.unmapBlob(blob.handle) }

    func closeBlob(_ blob: VenusBlob) { gpu.closeBlob(blob.handle) }

    func waitFence(context: UInt32, ring: UInt32, seq: UInt64,
                   timeoutNanoseconds: UInt64) throws(VenusError) -> Bool {
        do throws(SysError) {
            return try gpu.waitFence(context: context, ring: ring, seq: seq, timeoutNanoseconds: timeoutNanoseconds)
        } catch {
            throw VenusWifferTransport.error(error)
        }
    }

    func nowNanoseconds() -> UInt64 { Time.nanoseconds }

    func relax(_ iteration: Int) {
        if iteration < 64 { wiffer_pause() } else { Process.yield() }
    }
}
