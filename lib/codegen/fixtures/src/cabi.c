// C interoperability: c_direct calls the c_* functions here; c_through calls
// ir_* functions that the back end compiled, which change every argument in
// its own way and call c_* in turn. Both must give the same answers.
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned u32; typedef unsigned long long u64;
typedef signed char s8; typedef short s16; typedef int s32; typedef long long s64;
struct S12 { s32 a, b, c; }; struct FF { float x, y; }; struct DI { double d; s32 i; }; struct Big { s64 a[5]; };

u64 c_ints(u8 a, s8 b, u16 c, s16 d, u32 e, s32 f, u64 g, s8 h, u16 i, double j, float k, s32 l) {
  return a + (s64)b * 3 + c * 5ull + (s64)d * 7 + e * 11ull + (s64)f * 13 + g * 17 + (s64)h * 19 + i * 23ull + (u64)(s64)(j * 4) * 29 + (u64)(s64)(k * 8) * 31 + (s64)l * 37;
}
struct S12 c_s12(struct S12 s, s32 k) { struct S12 r = { s.a * k + s.c, s.b - k, s.c ^ s.a }; return r; }
struct FF c_ff(struct FF s, float k) { struct FF r = { s.x * k + s.y, s.y - k }; return r; }
struct DI c_di(struct DI s, s64 k) { struct DI r = { s.d + s.i, s.i * (s32)k }; return r; }
struct Big c_big(struct Big b, s32 k) { for (int i = 0; i < 5; i++) b.a[i] = b.a[i] * (i + k) + b.a[(i + 1) % 5]; return b; }
s8 c_narrow(s32 x) { return (s8)(x * 3); }
_Bool c_bool(u64 x) { return x & 4; }
u64 c_callback(u64 (*f)(u64, u64), u64 x) { return f(x, 3) * 5 + f(7, x); }

extern u64 ir_ints(u8, s8, u16, s16, u32, s32, u64, s8, u16, double, float, s32);
extern struct S12 ir_s12(struct S12, s32); extern struct FF ir_ff(struct FF, float); extern struct DI ir_di(struct DI, s64);
extern struct Big ir_big(struct Big, s32); extern s8 ir_narrow(s32); extern _Bool ir_bool(u64); extern u64 ir_callback(u64 (*)(u64, u64), u64);

static u64 mix(u64 h, u64 v) { h ^= v; h *= 0x100000001b3ull; return h ^ (h >> 29); }
static u64 f1(u64 a, u64 b) { return a * 7 - b; }
#define P(n) (x >> (n))
// D(k): what ir_* adds to argument k, done here for the direct calls.
#define BODY(pre, D) \
  u64 h = 1; \
  h = mix(h, pre##ints((u8)(P(0) + D(1)), (s8)(P(3) + D(2)), (u16)(P(5) + D(3)), (s16)(P(9) + D(4)), (u32)(P(11) + D(5)), (s32)(P(13) + D(6)), x + D(7), (s8)(P(17) + D(8)), (u16)(P(21) + D(9)), (double)(s32)P(23) + D(10), (float)(s16)P(31) + D(11), (s32)(P(29) + D(12)))); \
  struct S12 s = { (s32)(P(2) + D(1)), (s32)(P(7) + D(2)), (s32)(P(19) + D(3)) }; s = pre##s12(s, 5 + D(4)); h = mix(mix(mix(h, (u32)s.a), (u32)s.b), (u32)s.c); \
  struct FF f = { (float)(s16)P(4) + D(1), (float)(s16)P(8) + D(2) }; f = pre##ff(f, 2 + D(3)); h = mix(mix(h, (u64)(s64)f.x), (u64)(s64)f.y); \
  struct DI d = { (double)(s32)P(6) + D(1), (s32)(P(27) + D(2)) }; d = pre##di(d, 9 + D(3)); h = mix(mix(h, (u64)(s64)d.d), (u32)d.i); \
  struct Big b = { { (s64)(x + D(1)), (s64)(P(1) + D(2)), (s64)(P(2) + D(3)), (s64)(P(3) + D(4)), (s64)(P(4) + D(5)) } }; b = pre##big(b, 3 + D(6)); \
  for (int i = 0; i < 5; i++) h = mix(h, (u64)b.a[i]); \
  h = mix(h, (u64)(s64)pre##narrow((s32)(P(12) + D(1)))); h = mix(h, pre##bool(x + D(1))); h = mix(h, pre##bool(P(1) + D(1))); h = mix(h, pre##callback(f1, x + D(1))); return h;
#define ADD(k) (k)
#define NONE(k) 0
u64 c_direct(u64 x) { BODY(c_, ADD) }
u64 c_through(u64 x) { BODY(ir_, NONE) }
