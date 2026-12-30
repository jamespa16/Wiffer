# Local changes to vendor/swift-stdlib

No source edits. The only transformation: the 9 `.gyb` files in the EMBEDDED
list were expanded with upstream's `utils/gyb.py -DCMAKE_SIZEOF_VOID_P=8`
(x86_64 word size), and the output is checked in under the name without
`.gyb` (tools/swallow/vendor.sh).

Note: the pinned commit's EMBEDDED list has 240 entries, plus 5 appended
separately (SIMDVector, EmbeddedCasting, EmbeddedRuntime, EmbeddedStubs,
EmbeddedPrint) (SELF_HOST_ROADMAP.md
said 231 for the earlier look at `f1c11f0`).
