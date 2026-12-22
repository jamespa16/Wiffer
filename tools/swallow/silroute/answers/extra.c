// What swiftc's code needs and libwiffer doesn't have: what is dead in a real program but
// not at -Onone, and compiler-rt's 128-bit division, bit by bit.
#define DEAD(name) __attribute__((weak)) void name(void) { __builtin_trap(); }
DEAD(_swift_reportErrorAt)
DEAD(_swift_typedAllocate)
DEAD(_swift_typedDeallocate)

typedef unsigned __int128 u128;
static u128 divide(u128 a, u128 b, u128 *rest) {
    u128 q = 0, r = 0;
    for (int i = 127; i >= 0; i--) {
        unsigned top = (unsigned)(r >> 127);
        r = r << 1 | (a >> i & 1);
        if (top || r >= b) { r -= b; q |= (u128)1 << i; }
    }
    *rest = r;
    return q;
}
u128 __udivti3(u128 a, u128 b) { u128 r; return divide(a, b, &r); }
u128 __umodti3(u128 a, u128 b) { u128 r; divide(a, b, &r); return r; }
