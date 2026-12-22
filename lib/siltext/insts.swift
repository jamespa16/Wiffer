// The instruction grammar. Each opcode has one format string that drives both
// the parser and the printer, so an instruction is an opcode and a flat list of
// arguments (StxArg) in the order of the text.
//
// The language of the format strings (spaces between codes mean nothing):
//   'text'   that text, exactly
//   [a|b]    any number of attributes `[a] `, of these names     .attr
//   o        a value, with its type if the text gives one        .value
//   v        a value, never followed by a type                   .value
//   O  V     a comma-separated list of o / v, maybe empty
//   t        a SIL type, `$T`                                    .type
//   u        an AST type                                         .astType
//   m        nothing, or a SIL type and a space
//   g        a generic signature                                 .astType
//   S        nothing, or `<A, B>`                                .typeArgument
//   d        a declaration reference, `#A.b`                     .decl
//   s        a symbol, `@name`                                   .symbol
//   q        a quoted string                                     .string
//   n        an integer                                          .int / .bigInt
//   f        a float literal's bits, `0x...`                     .hex
//   i        a word                                              .word
//   w(a|b)   one of these words, and a space                     .word
//   b        a block                                             .block
//   B        a block and maybe `(` O `)`
//   C        profile counts, ` !true_count(1)`                   .word .int
//   W        nothing, or `, forwarding: @owned`                  .forwarding
//   Y        one o, or any other number of them in parentheses
//   J        O, then maybe `, [tail_elems] ` O
//   E  e  G  cases: declaration to block, declaration to value, value to block
//   D        a debug variable                                    .debugVariable
//   X        nothing, or `, transform { block }`                 .transform
//   K        a key path pattern
//   { ... }  optional: present if the text goes on with its first two codes,
//            which are a 'text' and an argument

/// The opcodes, spelled as in SIL. Their order is StxGrammar.rows'.
enum StxOpcode: UInt16, CaseIterable {
    case alloc_stack, alloc_pack, alloc_pack_metadata, alloc_ref, alloc_ref_dynamic, alloc_box
    case alloc_existential_box, alloc_global, dealloc_stack, dealloc_pack, dealloc_pack_metadata
    case dealloc_stack_ref, dealloc_ref, dealloc_partial_ref, dealloc_box, dealloc_existential_box, project_box
    case project_existential_box, begin_dealloc_ref, end_init_let_ref, debug_value, debug_step, load, store
    case load_borrow, store_borrow, begin_borrow, end_borrow, borrowed, make_borrow, dereference_borrow
    case make_addr_borrow, dereference_addr_borrow, dereference_borrow_addr, init_borrow_addr, end_lifetime
    case extend_lifetime, end_formal_scope, ignored_use, assign, assign_or_init, mark_uninitialized
    case mark_function_escape, mark_unresolved_non_copyable_value, mark_unresolved_reference_binding
    case mark_unresolved_move_addr, copyable_to_moveonlywrapper, copyable_to_moveonlywrapper_addr
    case moveonlywrapper_to_copyable, moveonlywrapper_to_copyable_addr, moveonlywrapper_to_copyable_box, copy_addr
    case explicit_copy_addr, destroy_addr, index_addr, tail_addr, index_raw_pointer, bind_memory, rebind_memory
    case begin_access, end_access, begin_unpaired_access, end_unpaired_access, strong_retain, strong_release
    case retain_value, retain_value_addr, release_value, release_value_addr, unmanaged_retain_value
    case unmanaged_release_value, unmanaged_autorelease_value, autorelease_value, strong_retain_unowned
    case unowned_retain, unowned_release, load_weak, store_weak, load_unowned, store_unowned, ref_to_unowned
    case unowned_to_ref, ref_to_unmanaged, unmanaged_to_ref, strong_copy_unowned_value
    case strong_copy_unmanaged_value, strong_copy_weak_value, unowned_copy_value, weak_copy_value
    case copy_unowned_value, is_unique, is_escaping_closure, destroy_not_escaped_closure, begin_cow_mutation
    case end_cow_mutation, end_cow_mutation_addr, fix_lifetime, copy_block, copy_block_without_escaping
    case mark_dependence, mark_dependence_addr, copy_value, explicit_copy_value, move_value, drop_deinit
    case destroy_value, unchecked_ownership, unchecked_ownership_conversion, function_ref, dynamic_function_ref
    case prev_dynamic_function_ref, global_addr, global_value, base_addr_for_offset, integer_literal
    case float_literal, string_literal, apply, begin_apply, abort_apply, end_apply, partial_apply, try_apply
    case thunk, builtin, merge_isolation_region, class_method, super_method, objc_method, objc_super_method
    case com_method, witness_method, `struct`, struct_extract, struct_element_addr, ref_element_addr
    case ref_tail_addr, vector_base_addr, destructure_struct, destructure_tuple, tuple, tuple_extract
    case tuple_element_addr, tuple_addr_constructor, object, vector, `enum`, unchecked_enum_data
    case init_enum_data_addr, inject_enum_addr, unchecked_take_enum_data_addr, unchecked_inplace_enum_data_addr
    case unchecked_borrow_enum_data_addr, select_enum, select_enum_addr, metatype, value_metatype
    case existential_metatype, objc_protocol, type_value, init_existential_addr, init_existential_value
    case init_existential_ref, init_existential_metatype, deinit_existential_addr, deinit_existential_value
    case open_existential_addr, open_existential_ref, open_com_existential, open_existential_metatype
    case open_existential_box, open_existential_box_value, open_existential_value, pack_length, dynamic_pack_index
    case pack_pack_index, scalar_pack_index, open_pack_element, pack_element_get, pack_element_set
    case tuple_pack_element_addr, tuple_pack_extract, project_block_storage, init_block_storage_header, upcast
    case address_to_pointer, pointer_to_address, unchecked_ref_cast, unchecked_ref_cast_addr, unchecked_addr_cast
    case unchecked_trivial_bit_cast, unchecked_bitwise_cast, unchecked_value_cast, ref_to_raw_pointer
    case raw_pointer_to_ref, convert_function, convert_escape_to_noescape, thin_to_thick_function
    case thick_to_objc_metatype, objc_to_thick_metatype, objc_metatype_to_object
    case objc_existential_metatype_to_object, ref_to_bridge_object, bridge_object_to_ref, bridge_object_to_word
    case value_to_bridge_object, classify_bridge_object, unconditional_checked_cast
    case unconditional_checked_cast_addr, implicitactor_to_opaqueisolation_cast, keypath, differentiable_function
    case linear_function, differentiable_function_extract, linear_function_extract
    case differentiability_witness_function, has_symbol, cond_fail, increment_profiler_counter, specify_test
    case diagnose, hop_to_executor, extract_executor, function_extract_isolation, get_async_continuation
    case get_async_continuation_addr, unreachable, `return`, return_borrow, `throw`, throw_addr, unwind, yield, br
    case cond_br, switch_value, switch_enum, switch_enum_addr, dynamic_method_br, checked_cast_br
    case checked_cast_addr_br, await_async_continuation
}

enum StxFormatCode: UInt8 {
    case text, attributes, value, bareValue, values, bareValues, type, astType, optionalType, signature
    case typeArguments, decl, symbol, string, int, hex, word, wordOf, block, branch, counts, forwarding
    case valueOrList, objectElements, blockCases, valueCases, valueBlockCases, debugVariable, transform, keyPath
    /// `a` is the index after the group.
    case optional
}

struct StxFormatOp {
    var code: StxFormatCode
    /// text: index in StxGrammar.texts; attributes, wordOf: in `sets`.
    var a: Int = 0
}

final class StxGrammar {
    /// Everything after the opcode, per opcode, in StxOpcode's order.
    static let rows: [(name: StaticString, format: StaticString)] = [
        ("alloc_stack", "[dynamic_lifetime|lexical|var_decl|moveable_value_debuginfo|non_nested] t D"),
        ("alloc_pack", "t"),
        ("alloc_pack_metadata", "[non_nested] t"),
        ("alloc_ref", "[bare|objc|stack|non_nested|tail_elems] t"),
        ("alloc_ref_dynamic", "[objc|stack|non_nested|tail_elems] o ', ' t"),
        ("alloc_box", "[dynamic_lifetime|reflection|pointer_escape|inferred_immutable|moveable_value_debuginfo] t D"),
        ("alloc_existential_box", "t ', ' t"),
        ("alloc_global", "s"),
        ("dealloc_stack", "o"),
        ("dealloc_pack", "o"),
        ("dealloc_pack_metadata", "o"),
        ("dealloc_stack_ref", "o"),
        ("dealloc_ref", "o"),
        ("dealloc_partial_ref", "o ', ' o"),
        ("dealloc_box", "[dead_end] o"),
        ("dealloc_existential_box", "o ', ' t"),
        ("project_box", "o ', ' n"),
        ("project_existential_box", "t ' in ' o"),
        ("begin_dealloc_ref", "o ' of ' o"),
        ("end_init_let_ref", "o"),
        ("debug_value", "[moveable_value_debuginfo|poison|trace] Y D X"),
        ("debug_step", ""),
        ("load", "[take|copy|trivial] o"),
        ("store", "v ' to ' [init|assign|trivial] o"),
        ("load_borrow", "[unchecked] o"),
        ("store_borrow", "v ' to ' o"),
        ("begin_borrow", "[lexical|pointer_escape|var_decl|fixed] o"),
        ("end_borrow", "o"),
        ("borrowed", "o ' from (' O ')'"),
        ("make_borrow", "o"),
        ("dereference_borrow", "o"),
        ("make_addr_borrow", "o"),
        ("dereference_addr_borrow", "o"),
        ("dereference_borrow_addr", "o"),
        ("init_borrow_addr", "o ' with ' o"),
        ("end_lifetime", "o"),
        ("extend_lifetime", "o"),
        ("end_formal_scope", "o"),
        ("ignored_use", "o"),
        ("assign", "v ' to ' [init|reassign|reinit] o"),
        ("assign_or_init", "[init|set|assign] d ', ' w(self|local) o ', value ' o ', init ' o ', set ' o"),
        ("mark_uninitialized", "[var|rootself|crossmodulerootself|derivedself|derivedselfonly|delegatingself|delegatingselfallocated|out] o W"),
        ("mark_function_escape", "O"),
        ("mark_unresolved_non_copyable_value", "[strict|consumable_and_assignable|no_consume_or_assign|assignable_but_not_consumable|initable_but_not_consumable] o"),
        ("mark_unresolved_reference_binding", "[inout] o"),
        ("mark_unresolved_move_addr", "v ' to ' o"),
        ("copyable_to_moveonlywrapper", "[owned|guaranteed] o"),
        ("copyable_to_moveonlywrapper_addr", "o"),
        ("moveonlywrapper_to_copyable", "[owned|guaranteed] o"),
        ("moveonlywrapper_to_copyable_addr", "o"),
        ("moveonlywrapper_to_copyable_box", "o"),
        ("copy_addr", "[take] v ' to ' [init] o"),
        ("explicit_copy_addr", "[take] v ' to ' [init] o"),
        ("destroy_addr", "o"),
        ("index_addr", "[stack_protection|projection] o ', ' o"),
        ("tail_addr", "o ', ' o ', ' t"),
        ("index_raw_pointer", "o ', ' o"),
        ("bind_memory", "o ', ' o ' to ' t"),
        ("rebind_memory", "o ' to ' o"),
        ("begin_access", "[read|modify|init|deinit|unknown|static|dynamic|unsafe|signed|no_nested_conflict|builtin|unresolved] o"),
        ("end_access", "[abort] o"),
        ("begin_unpaired_access", "[read|modify|init|deinit|unknown|static|dynamic|unsafe|signed|no_nested_conflict|builtin] o ', ' o"),
        ("end_unpaired_access", "[abort|unknown|static|dynamic|unsafe|signed|builtin] o"),
        ("strong_retain", "[nonatomic] o"),
        ("strong_release", "[nonatomic] o"),
        ("retain_value", "[nonatomic] o"),
        ("retain_value_addr", "[nonatomic] o"),
        ("release_value", "[nonatomic] o"),
        ("release_value_addr", "[nonatomic] o"),
        ("unmanaged_retain_value", "[nonatomic] o"),
        ("unmanaged_release_value", "[nonatomic] o"),
        ("unmanaged_autorelease_value", "[nonatomic] o"),
        ("autorelease_value", "[nonatomic] o"),
        ("strong_retain_unowned", "[nonatomic] o"),
        ("unowned_retain", "[nonatomic] o"),
        ("unowned_release", "[nonatomic] o"),
        ("load_weak", "[take] o"),
        ("store_weak", "v ' to ' [init] o"),
        ("load_unowned", "[take] o"),
        ("store_unowned", "v ' to ' [init] o"),
        ("ref_to_unowned", "o ' to ' t W"),
        ("unowned_to_ref", "o ' to ' t W"),
        ("ref_to_unmanaged", "o ' to ' t W"),
        ("unmanaged_to_ref", "o ' to ' t W"),
        ("strong_copy_unowned_value", "o"),
        ("strong_copy_unmanaged_value", "o"),
        ("strong_copy_weak_value", "o"),
        ("unowned_copy_value", "o"),
        ("weak_copy_value", "o"),
        ("copy_unowned_value", "o"),
        ("is_unique", "o"),
        ("is_escaping_closure", "[objc] o"),
        ("destroy_not_escaped_closure", "[objc] o"),
        ("begin_cow_mutation", "[native] o"),
        ("end_cow_mutation", "[keep_unique] o"),
        ("end_cow_mutation_addr", "o"),
        ("fix_lifetime", "o"),
        ("copy_block", "o"),
        ("copy_block_without_escaping", "o ' withoutEscaping ' o"),
        ("mark_dependence", "[unresolved|nonescaping] o ' on ' o W"),
        ("mark_dependence_addr", "[unresolved|nonescaping] o ' on ' o"),
        ("copy_value", "o"),
        ("explicit_copy_value", "o"),
        ("move_value", "[allows_diagnostics|lexical|pointer_escape|var_decl] o"),
        ("drop_deinit", "o"),
        ("destroy_value", "[dead_end|poison] o"),
        ("unchecked_ownership", "o"),
        ("unchecked_ownership_conversion", "o ', @' i ' to @' i"),
        ("function_ref", "s ' : ' t"),
        ("dynamic_function_ref", "s ' : ' t"),
        ("prev_dynamic_function_ref", "s ' : ' t"),
        ("global_addr", "s ' : ' t {' depends_on ' v}"),
        ("global_value", "[bare] s ' : ' t"),
        ("base_addr_for_offset", "t"),
        ("integer_literal", "t ', ' n"),
        ("float_literal", "t ', ' f"),
        ("string_literal", "w(utf8|bytes|oslog|objc_selector) q"),
        ("apply", "[nothrow|noasync|callee_isolation|caller_isolation] v S '(' V ') : ' t"),
        ("begin_apply", "[nothrow|noasync|unresolved|callee_isolation|caller_isolation] v S '(' V ') : ' t"),
        ("abort_apply", "v"),
        ("end_apply", "v {' as ' t}"),
        ("partial_apply", "[callee_guaranteed|nonisolated_nonsending|isolated_any|on_stack|non_nested|called_at_most_once|called_once] v S '(' V ') : ' t"),
        ("try_apply", "[noasync|callee_isolation|caller_isolation] v S '(' V ') : ' t ', normal ' b ', error ' b C"),
        ("thunk", "[identity] v S '() : ' t"),
        ("builtin", "q S '(' O ') : ' t"),
        ("merge_isolation_region", "O"),
        ("class_method", "o ', ' d {' : ' u} ', ' t"),
        ("super_method", "o ', ' d {' : ' u} ', ' t"),
        ("objc_method", "o ', ' d {' : ' u} ', ' t"),
        ("objc_super_method", "o ', ' d {' : ' u} ', ' t"),
        ("com_method", "o ', ' d {' : ' u} ', ' t"),
        ("witness_method", "t ', ' d {' : ' u} {', ' o} ' : ' t"),
        ("struct", "t ' (' O ')' W"),
        ("struct_extract", "o ', ' d W"),
        ("struct_element_addr", "o ', ' d"),
        ("ref_element_addr", "[immutable] o ', ' d"),
        ("ref_tail_addr", "[immutable] o ', ' t"),
        ("vector_base_addr", "o"),
        ("destructure_struct", "o W"),
        ("destructure_tuple", "o W"),
        ("tuple", "m '(' O ')' W"),
        ("tuple_extract", "o ', ' n W"),
        ("tuple_element_addr", "o ', ' n"),
        ("tuple_addr_constructor", "[init|assign] o ' with (' O ')'"),
        ("object", "t ' (' J ')'"),
        ("vector", "'(' O ')'"),
        ("enum", "t ', ' d {', ' o} W"),
        ("unchecked_enum_data", "o ', ' d W"),
        ("init_enum_data_addr", "o ', ' d"),
        ("inject_enum_addr", "o ', ' d"),
        ("unchecked_take_enum_data_addr", "o ', ' d"),
        ("unchecked_inplace_enum_data_addr", "o ', ' d"),
        ("unchecked_borrow_enum_data_addr", "o ', ' d ' in ' o"),
        ("select_enum", "o e ' : ' t"),
        ("select_enum_addr", "o e ' : ' t"),
        ("metatype", "t"),
        ("value_metatype", "t ', ' o"),
        ("existential_metatype", "t ', ' o"),
        ("objc_protocol", "d ' : ' t"),
        ("type_value", "t ' for ' u"),
        ("init_existential_addr", "o ', ' t"),
        ("init_existential_value", "o ', ' t ', ' t"),
        ("init_existential_ref", "o ' : ' t ', ' t W"),
        ("init_existential_metatype", "o ', ' t"),
        ("deinit_existential_addr", "o"),
        ("deinit_existential_value", "o"),
        ("open_existential_addr", "w(immutable_access|mutable_access) o ' to ' t"),
        ("open_existential_ref", "o ' to ' t W"),
        ("open_com_existential", "o ' to ' t W"),
        ("open_existential_metatype", "o ' to ' t"),
        ("open_existential_box", "o ' to ' t"),
        ("open_existential_box_value", "o ' to ' t W"),
        ("open_existential_value", "o ' to ' t W"),
        ("pack_length", "t"),
        ("dynamic_pack_index", "v ' of ' t"),
        ("pack_pack_index", "n ', ' v ' of ' t"),
        ("scalar_pack_index", "n ' of ' t"),
        ("open_pack_element", "v ' of ' g ' at ' S ', shape ' t ', id ' n"),
        ("pack_element_get", "v ' of ' o ' as ' t"),
        ("pack_element_set", "o ' into ' v ' of ' o"),
        ("tuple_pack_element_addr", "v ' of ' o ' as ' t"),
        ("tuple_pack_extract", "v ' of ' o ' as ' t"),
        ("project_block_storage", "o"),
        ("init_block_storage_header", "o ', invoke ' v S ' : ' t ', type ' t"),
        ("upcast", "o ' to ' t W"),
        ("address_to_pointer", "[stack_protection] o ' to ' t"),
        ("pointer_to_address", "o ' to ' [strict|invariant|align] t"),
        ("unchecked_ref_cast", "o ' to ' t W"),
        ("unchecked_ref_cast_addr", "' ' u ' in ' o ' to ' u ' in ' o"),
        ("unchecked_addr_cast", "o ' to ' t"),
        ("unchecked_trivial_bit_cast", "o ' to ' t"),
        ("unchecked_bitwise_cast", "o ' to ' t"),
        ("unchecked_value_cast", "o ' to ' t W"),
        ("ref_to_raw_pointer", "o ' to ' t"),
        ("raw_pointer_to_ref", "[immortal] o ' to ' t"),
        ("convert_function", "o ' to ' [without_actually_escaping|without_actually_discarding] t W"),
        ("convert_escape_to_noescape", "[not_guaranteed] o ' to ' t W"),
        ("thin_to_thick_function", "o ' to ' t W"),
        ("thick_to_objc_metatype", "o ' to ' t"),
        ("objc_to_thick_metatype", "o ' to ' t"),
        ("objc_metatype_to_object", "o ' to ' t"),
        ("objc_existential_metatype_to_object", "o ' to ' t"),
        ("ref_to_bridge_object", "o ', ' o W"),
        ("bridge_object_to_ref", "o ' to ' t W"),
        ("bridge_object_to_word", "o ' to ' t"),
        ("value_to_bridge_object", "o"),
        ("classify_bridge_object", "o"),
        ("unconditional_checked_cast", "[prohibit_isolated_conformances] o ' to ' u W"),
        ("unconditional_checked_cast_addr", "[prohibit_isolated_conformances|copy] u ' in ' o ' to ' u ' in ' o"),
        ("implicitactor_to_opaqueisolation_cast", "o"),
        ("keypath", "t ', ' K"),
        ("differentiable_function", "[parameters|results] o {' with_derivative {' o ', ' o '}'}"),
        ("linear_function", "[parameters] o {' with_transpose ' o}"),
        ("differentiable_function_extract", "[original|jvp|vjp] o {' as ' t} W"),
        ("linear_function_extract", "[original|transpose] o W"),
        ("differentiability_witness_function", "[jvp|vjp|transpose|forward|reverse|normal|linear|parameters|results] {g ' '} s ' : ' t {' as ' t}"),
        ("has_symbol", "d"),
        ("cond_fail", "o {', ' q}"),
        ("increment_profiler_counter", "n ', ' q ', num_counters ' n ', hash ' n"),
        ("specify_test", "q"),
        ("diagnose", "[unpermitted_copy|let_reinit] o"),
        ("hop_to_executor", "[mandatory] o"),
        ("extract_executor", "o"),
        ("function_extract_isolation", "o"),
        ("get_async_continuation", "[throws] u"),
        ("get_async_continuation_addr", "[throws] u ', ' o"),
        ("unreachable", ""),
        ("return", "o"),
        ("return_borrow", "o ' from_scopes (' O ')'"),
        ("throw", "o"),
        ("throw_addr", ""),
        ("unwind", ""),
        ("yield", "Y ', resume ' b ', unwind ' b"),
        ("br", "B"),
        ("cond_br", "v ', ' B ', ' B C"),
        ("switch_value", "o G"),
        ("switch_enum", "o E W"),
        ("switch_enum_addr", "o E"),
        ("dynamic_method_br", "o ', ' d ', ' b ', ' b"),
        ("checked_cast_br", "[prohibit_isolated_conformances|exact] u ' in ' o ' to ' u ', ' b ', ' b C W"),
        ("checked_cast_addr_br", "[prohibit_isolated_conformances] w(take_always|take_on_success|copy_on_success|borrow_always|test_only) u ' in ' o ' to ' u {' in ' o} ', ' b ', ' b C"),
        ("await_async_continuation", "o ', resume ' b {', error ' b}"),
    ]

    var ops: [StxFormatOp] = []
    /// Where each opcode's ops start; one more at the end.
    var starts: [Int] = []
    var texts: [[UInt8]] = []
    var sets: [[StxName]] = []
    var opNames: [StxName] = []
    /// Opcode + 1 by name id, 0 for names that are not opcodes.
    private var opcodes: [UInt16] = []

    @inline(__always) func opcode(_ n: StxName) -> StxOpcode? {
        guard Int(n.id) < opcodes.count, opcodes[Int(n.id)] != 0 else { return nil }
        return StxOpcode(rawValue: opcodes[Int(n.id)] - 1)
    }

    func build(_ ctx: StxContext) {
        for (i, n) in opNames.enumerated() {
            while opcodes.count <= Int(n.id) { opcodes.append(0) }
            opcodes[Int(n.id)] = UInt16(i + 1)
        }
        for r in Self.rows { starts.append(ops.count); compile(r.format, ctx) }
        starts.append(ops.count)
    }

    private func compile(_ format: StaticString, _ ctx: StxContext) {
        let f = UnsafeBufferPointer(start: format.utf8Start, count: format.utf8CodeUnitCount)
        var i = 0, group = -1
        func names(_ close: UInt8) -> [StxName] {
            var out: [StxName] = []
            i += 1
            var s = i
            while f[i] != close {
                if f[i] == 0x7c { out.append(ctx.intern(UnsafeBufferPointer(rebasing: f[s..<i]))); s = i + 1 }
                i += 1
            }
            out.append(ctx.intern(UnsafeBufferPointer(rebasing: f[s..<i])))
            return out
        }
        while i < f.count {
            let code: StxFormatCode
            switch f[i] {
            case 0x20: i += 1; continue
            case 0x27: // '
                let s = i + 1
                i = s
                while f[i] != 0x27 { i += 1 }
                texts.append(Array(f[s..<i]))
                ops.append(StxFormatOp(code: .text, a: texts.count - 1))
                i += 1
                continue
            case 0x5b: sets.append(names(0x5d)); ops.append(StxFormatOp(code: .attributes, a: sets.count - 1)); i += 1; continue
            case 0x7b: group = ops.count; ops.append(StxFormatOp(code: .optional)); i += 1; continue
            case 0x7d: ops[group].a = ops.count; i += 1; continue
            case UInt8(ascii: "w"):
                i += 1
                sets.append(names(0x29)); ops.append(StxFormatOp(code: .wordOf, a: sets.count - 1)); i += 1; continue
            case UInt8(ascii: "o"): code = .value
            case UInt8(ascii: "v"): code = .bareValue
            case UInt8(ascii: "O"): code = .values
            case UInt8(ascii: "V"): code = .bareValues
            case UInt8(ascii: "t"): code = .type
            case UInt8(ascii: "u"): code = .astType
            case UInt8(ascii: "m"): code = .optionalType
            case UInt8(ascii: "g"): code = .signature
            case UInt8(ascii: "S"): code = .typeArguments
            case UInt8(ascii: "d"): code = .decl
            case UInt8(ascii: "s"): code = .symbol
            case UInt8(ascii: "q"): code = .string
            case UInt8(ascii: "n"): code = .int
            case UInt8(ascii: "f"): code = .hex
            case UInt8(ascii: "i"): code = .word
            case UInt8(ascii: "b"): code = .block
            case UInt8(ascii: "B"): code = .branch
            case UInt8(ascii: "C"): code = .counts
            case UInt8(ascii: "W"): code = .forwarding
            case UInt8(ascii: "Y"): code = .valueOrList
            case UInt8(ascii: "J"): code = .objectElements
            case UInt8(ascii: "E"): code = .blockCases
            case UInt8(ascii: "e"): code = .valueCases
            case UInt8(ascii: "G"): code = .valueBlockCases
            case UInt8(ascii: "D"): code = .debugVariable
            case UInt8(ascii: "X"): code = .transform
            default: code = .keyPath // K
            }
            ops.append(StxFormatOp(code: code))
            i += 1
        }
    }
}
