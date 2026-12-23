// The functions that EmbeddedShims.h defines inline: SIL only declares them, `[clang f]`.
//
// A heap object starts with the address of its metadata: the superclass, the destroyer
// (the object is `self`), the destroyer of the fields. A type's metadata has the address
// of its value witness table one word before it.

private enum SlwWitness {
    static let destroy: Int64 = 8, copy: Int64 = 16, take: Int64 = 32, getTag: Int64 = 48, storeTag: Int64 = 56, size: Int64 = 64, flags: Int64 = 80
}

extension SlwModule {
    func lowerShim(_ name: String, _ function: Function) throws(SlwError) {
        let f = code, s = try signature(function.loweredFunctionType.rawType.bridged)
        f.begin(symbol: try symbol(function), sig: s.sig)
        func parameters(_ n: Int) throws(SlwError) {
            let p = module.signatures[Int(s.sig)].params
            guard p.count == n, p.allSatisfy({ $0.type == .i64 }) else { throw SlwError("another declaration than EmbeddedShims.h has") }
        }
        func results(_ t: [CgType]) throws(SlwError) {
            guard module.signatures[Int(s.sig)].results == t else { throw SlwError("another declaration than EmbeddedShims.h has") }
        }
        /// A witness takes values and the metadata, and may return an address.
        func witness(_ metadata: Int32, _ at: Int64, _ args: [Int32], returns: Bool) throws(SlwError) {
            let sig = try cg { () throws(CgError) in try module.libcallSignature([CgType](repeating: .i64, count: args.count + 1), returns ? [.i64] : []) }
            f.call(indirect: f.load(.i64, f.load(.i64, metadata, -8), at), sig, args + [metadata])
        }
        func destroyer() throws(SlwError) -> Int32 {
            try cg { () throws(CgError) in try module.signature(CgSignature(.swallow, [CgParam(.i64, .selfContext)], [])) }
        }

        switch name {
        case "_swift_embedded_get_heap_object_metadata_pointer":
            try parameters(1); try results([.i64])
            f.ret([f.load(.i64, f.arg(0))])
        case "_swift_embedded_set_heap_object_metadata_pointer":
            try parameters(2); try results([])
            f.store(f.arg(1), f.arg(0))
            f.ret()
        case "_swift_embedded_invoke_heap_object_destroy":
            try parameters(1); try results([])
            f.call(indirect: f.load(.i64, f.load(.i64, f.arg(0)), 8), try destroyer(), [f.arg(0)])
            f.ret()
        case "_swift_embedded_invoke_heap_object_optional_ivardestroyer":
            try parameters(2); try results([])
            let d = f.load(.i64, f.arg(1), 16), has = f.block(), end = f.block()
            f.br(f.icmp(.ne, d, f.iconst(.i64, 0)), has, [], end)
            f.start(has)
            f.call(indirect: d, try destroyer(), [f.arg(0)])
            f.jump(end)
            f.start(end)
            f.ret()
        case "_swift_embedded_metadata_get_size":
            try parameters(1); try results([.i64])
            f.ret([f.load(.i64, f.load(.i64, f.arg(0), -8), SlwWitness.size)])
        case "_swift_embedded_metadata_get_align_mask":
            try parameters(1); try results([.i64])
            f.ret([f.bin(.and, f.conv(.zext, f.load(.i32, f.load(.i64, f.arg(0), -8), SlwWitness.flags), to: .i64), f.iconst(.i64, 0xFF))])
        case "_swift_embedded_metadata_get_vwt_flags":
            try parameters(1); try results([.i32])
            f.ret([f.load(.i32, f.load(.i64, f.arg(0), -8), SlwWitness.flags)])
        case "_swift_embedded_metadata_destroy":
            try parameters(2); try results([])
            try witness(f.arg(0), SlwWitness.destroy, [f.arg(1)], returns: false)
            f.ret()
        case "_swift_embedded_metadata_initialize_with_copy", "_swift_embedded_metadata_initialize_with_take":
            try parameters(3); try results([])
            try witness(f.arg(0), name == "_swift_embedded_metadata_initialize_with_copy" ? SlwWitness.copy : SlwWitness.take, [f.arg(1), f.arg(2)], returns: true)
            f.ret()
        case "_swift_embedded_metadata_get_enum_tag_single_payload", "_swift_embedded_metadata_store_enum_tag_single_payload":
            // (metadata, value, empty cases), or (metadata, value, case, empty cases)
            let isGet = name == "_swift_embedded_metadata_get_enum_tag_single_payload", words = [CgType](repeating: .i32, count: isGet ? 1 : 2)
            guard module.signatures[Int(s.sig)].params.map({ $0.type }) == [.i64, .i64] + words else { throw SlwError("another declaration than EmbeddedShims.h has") }
            try results(isGet ? [.i32] : [])
            let sig = try cg { () throws(CgError) in try module.libcallSignature([.i64] + words + [.i64], isGet ? [.i32] : []) }
            let r = f.call(indirect: f.load(.i64, f.load(.i64, f.arg(0), -8), isGet ? SlwWitness.getTag : SlwWitness.storeTag), sig,
                           [f.arg(1)] + words.indices.map { f.arg($0 + 2) } + [f.arg(0)])
            f.ret(isGet ? [r] : [])
        case "_swift_embedded_initialize_box":
            try parameters(3); try results([])
            try witness(f.arg(0), SlwWitness.copy, [f.arg(1), f.arg(2)], returns: true)
            f.ret()
        case "_swift_embedded_invoke_box_destroy":
            try parameters(1); try results([])
            let metadata = f.load(.i64, f.arg(0))
            let mask = f.bin(.and, f.conv(.zext, f.load(.i32, f.load(.i64, metadata, -8), SlwWitness.flags), to: .i64), f.iconst(.i64, 0xFF))
            let at = f.bin(.and, f.bin(.add, mask, f.iconst(.i64, 16)), f.bin(.xor, mask, f.iconst(.i64, -1)))
            try witness(metadata, SlwWitness.destroy, [f.ptradd(f.arg(0), at)], returns: false)
            f.ret()
        case "_swift_embedded_error_store_destroy":
            try parameters(1); try results([])
            f.store(f.symaddr(helper(.destroyError)), f.arg(0))
            f.ret()
        case "_swift_embedded_kp_invokeGetter", "_swift_embedded_kp_invokeSetter":
            // (accessor, where the value is or goes, base, captured arguments, their size)
            try parameters(5); try results([])
            f.call(indirect: f.arg(0), try swallow(4, []), [f.arg(1), f.arg(2), f.arg(3), f.arg(4)])
            f.ret()
        case "_swift_stdlib_memcmp":
            try parameters(3); try results([.i32])
            f.tailcall(try runtime("memcmp"), s.sig, [f.arg(0), f.arg(1), f.arg(2)])
        case "_swift_stdlib_strlen":
            try parameters(1); try results([.i64])
            f.tailcall(try runtime("strlen"), s.sig, [f.arg(0)])
        default: if !(try lowerMachine(name, s)) { throw SlwError("no such function in EmbeddedShims.h or bridge.h") }
        }
    }
}
