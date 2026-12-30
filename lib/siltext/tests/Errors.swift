// Bad input, and where the error must point. Values and blocks are resolved at
// the end of a body: an undefined one points at its instruction, a second
// definition only at the body's end.

func errorTable(_ head: String) -> [(String, String, Int, Int, String)] {
    [
        ("unknown top level", "sil_nothing @f\n", 1, 1, "unknown kind of item"),
        ("unknown instruction", head + "  %0 = frobnicate %1 : $Int\n}\n", 3, 8, "unknown instruction"),
        ("missing type", head + "  %0 = alloc_stack\n}\n", 4, 1, "expected a type ($...)"),
        ("missing comma", head + "  %0 = struct_extract %0 : $S #S.a\n}\n", 3, 30, "expected ','"),
        ("undefined value", head + "  return %7 : $()\n}\n", 3, 3, "undefined value"),
        ("undefined block", head + "  br bb9\n}\n", 3, 3, "undefined block"),
        ("value defined twice", head + "  %0 = tuple ()\n  %0 = tuple ()\n  return %0 : $()\n}\n", 6, 2, "a value is defined twice in the body that ends here"),
        ("block defined twice", head + "  br bb0\nbb0:\n  unreachable\n}\n", 6, 2, "a block is defined twice in the body that ends here"),
        ("no closing brace", head + "  unreachable\n", 4, 1, "unterminated body"),
        ("unclosed string", "sil @\"f : $() -> ()\n", 1, 6, "unterminated string"),
        ("bad linkage", "sil sideways @f : $@convention(thin) () -> ()\n", 1, 5, "expected a symbol (@...)"),
        ("unknown attribute", "sil [sparkling] @f : $@convention(thin) () -> ()\n", 1, 6, "unknown attribute"),
        ("bad result count", head + "  (%0, %1 = destructure_tuple %2 : $(Int, Int)\n}\n", 3, 11, "expected ')'"),
        ("bad literal", head + "  %0 = integer_literal $Builtin.Int64, x\n}\n", 3, 40, "expected a number"),
        ("bad float", head + "  %0 = float_literal $Builtin.FPIEEE64, 0xZZ\n}\n", 3, 43, "expected a float's bits (0x...)"),
        ("vtable entry", "sil_vtable C {\n  #C.f: @g\n  nonsense\n}\n", 3, 3, "expected a declaration reference (#...)"),
        ("bad stage", "sil_stage cooked\n", 1, 11, "expected raw, canonical or lowered"),
    ]
}
