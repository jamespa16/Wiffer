// Checks the test interpreter (tests/x86_interp.swift) against real
// compilers: this file is built for x86-64 by clang at several levels and
// for the host by clang, where it runs; gen.sh stores the host's answers.
// Everything is deterministic and portable: no NaN bits, no overflow UB.
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned u32; typedef unsigned long long u64;
typedef signed char s8; typedef short s16; typedef int s32; typedef long long s64;

static u64 mix(u64 h, u64 v) { h ^= v; h *= 0x100000001b3ull; return h ^ (h >> 29); }
static u64 next(u64 *s) { u64 x = *s; x ^= x << 13; x ^= x >> 7; x ^= x << 17; return *s = x; }
static u64 dbits(double d) { u64 v; __builtin_memcpy(&v, &d, 8); return d != d ? 1 : v; }
static u64 fbits(float d) { u32 v; __builtin_memcpy(&v, &d, 4); return d != d ? 1 : v; }

#define INT(T, U, name) __attribute__((noinline)) static u64 name(u64 seed) { \
  u64 h = seed; \
  for (int i = 0; i < 60; i++) { \
    U a = (U)next(&seed), b = (U)(next(&seed) >> (next(&seed) & 31)); int n = next(&seed) & (sizeof(T) * 8 - 1); \
    T sa = (T)a, sb = (T)b; T r; U ur; \
    h = mix(h, (U)(a + b)); h = mix(h, (U)(a - b)); h = mix(h, (U)((u64)a * b)); h = mix(h, (U)(a << n)); \
    h = mix(h, a >> n); h = mix(h, (u64)(s64)(T)(sa >> n)); h = mix(h, a & b); h = mix(h, a | b); h = mix(h, a ^ b); h = mix(h, (U)~a); \
    h = mix(h, (U)((a << n) | (a >> ((sizeof(T) * 8 - n) & (sizeof(T) * 8 - 1))))); \
    if (b) { h = mix(h, a / b); h = mix(h, a % b); } \
    if (sb && !(sb == -1)) { h = mix(h, (u64)(s64)(T)(sa / sb)); h = mix(h, (u64)(s64)(T)(sa % sb)); } \
    h = mix(h, __builtin_add_overflow(sa, sb, &r)); h = mix(h, (U)r); h = mix(h, __builtin_sub_overflow(sa, sb, &r)); h = mix(h, (U)r); \
    h = mix(h, __builtin_mul_overflow(sa, sb, &r)); h = mix(h, (U)r); h = mix(h, __builtin_add_overflow(a, b, &ur)); h = mix(h, __builtin_sub_overflow(a, b, &ur)); \
    h = mix(h, __builtin_mul_overflow(a, b, &ur)); h = mix(h, ur); \
    h = mix(h, (a < b) + 2 * (a <= b) + 4 * (sa < sb) + 8 * (sa <= sb) + 16 * (a == b) + 32 * (sa > 0)); \
    h = mix(h, sa < sb ? a : b); h = mix(h, a > b ? a : (U)(b + 1)); \
    h = mix(h, a / 7 + a % 10); h = mix(h, (u64)(s64)(T)(sa / 10)); \
  } return h; }
INT(s8, u8, int8) INT(s16, u16, int16) INT(s32, u32, int32) INT(s64, u64, int64)

__attribute__((noinline)) static u64 bits(u64 seed) {
  u64 h = seed;
  for (int i = 0; i < 100; i++) {
    u64 a = next(&seed) >> (next(&seed) & 63), b = next(&seed) | 1; u32 c = (u32)a | 1;
    h = mix(h, __builtin_clzll(a | 1)); h = mix(h, __builtin_ctzll(b << (i & 63) | 1ull << 63)); h = mix(h, __builtin_clz(c)); h = mix(h, __builtin_ctz(c));
    h = mix(h, __builtin_popcountll(a)); h = mix(h, __builtin_bswap64(a)); h = mix(h, __builtin_bswap32(c)); h = mix(h, __builtin_bswap16((u16)a));
    unsigned __int128 p = (unsigned __int128)a * b; h = mix(h, (u64)(p >> 64)); __int128 q = (__int128)(s64)a * (s64)b; h = mix(h, (u64)(q >> 64));
    p += b; p -= a; p <<= i & 127; h = mix(h, (u64)p); h = mix(h, (u64)(p >> 64)); q >>= i & 127; h = mix(h, (u64)q); h = mix(h, p > (unsigned __int128)q);
    h = mix(h, (a >> (i & 63)) & 1); h = mix(h, (s64)(s8)a); h = mix(h, (s64)(s16)a); h = mix(h, (s64)(s32)a);
  }
  return h;
}
__attribute__((noinline)) static u64 doubles(u64 seed) {
  u64 h = seed;
  for (int i = 0; i < 100; i++) {
    double a = (double)(s64)next(&seed) / 1024, b = (double)(s32)next(&seed) / 3, c = (double)next(&seed); float f = (float)a, g = (float)(s32)next(&seed);
    h = mix(h, dbits(a + b)); h = mix(h, dbits(a - b)); h = mix(h, dbits(a * b)); h = mix(h, dbits(a / b)); h = mix(h, dbits(-a)); h = mix(h, dbits(__builtin_fabs(a)));
    h = mix(h, dbits(__builtin_sqrt(__builtin_fabs(b)))); h = mix(h, fbits(f + g)); h = mix(h, fbits(f * g)); h = mix(h, fbits(f / g)); h = mix(h, fbits(f - g)); h = mix(h, dbits(f)); h = mix(h, dbits(c));
    h = mix(h, (a < b) + 2 * (a <= b) + 4 * (a == b) + 8 * (a != b) + 16 * (f > g) + 32 * !(a >= b)); h = mix(h, (u64)(s64)(b * 7)); h = mix(h, (u32)(s32)b); h = mix(h, (u64)(b < 0 ? -b : b));
    h = mix(h, dbits(a < b ? a : b)); h = mix(h, dbits(a > b ? a : c)); h = mix(h, dbits((double)(u32)next(&seed))); h = mix(h, fbits((float)next(&seed))); h = mix(h, dbits(__builtin_copysign(c, b)));
    double n = b - b; n = n / n; h = mix(h, (n == n) + 2 * (n < b) + 4 * !(n < b) + 8 * (n != b));
  }
  return h;
}
struct big { u64 a[9]; }; struct mid { double x; int y; };
__attribute__((noinline)) static struct big fill(u64 s) { struct big b; for (int i = 0; i < 9; i++) b.a[i] = s * (i + 3); return b; }
__attribute__((noinline)) static u64 use(struct big b, struct mid m, u8 c, s16 d, double e, float f) { return b.a[3] ^ b.a[8] ^ dbits(m.x + e) ^ (u64)(m.y + c + d) ^ fbits(f); }
static u64 even(u64 n, u64 h); static u64 odd(u64 n, u64 h) { return n ? even(n - 1, mix(h, n)) : h; }
__attribute__((noinline)) static u64 even(u64 n, u64 h) { return n ? odd(n - 1, h * 3) : h; }
__attribute__((noinline)) static u64 sw(u32 k, u64 h) {
  switch (k) { case 0: return h + 1; case 1: return h * 5; case 2: return h ^ 77; case 3: return h - 9; case 4: return ~h; case 5: return h >> 3; case 7: return h << 2; case 900: return 1; case 100000: return 2; default: return h; }
}
static u64 (*table[4])(u64) = { int8, int32, bits, int16 };
static u64 atomics(u64 seed) {
  static u64 x; static u32 y; u64 h = seed;
  __atomic_store_n(&x, seed, __ATOMIC_SEQ_CST); h = mix(h, __atomic_fetch_add(&x, 5, __ATOMIC_SEQ_CST)); h = mix(h, __atomic_fetch_sub(&x, 3, __ATOMIC_ACQ_REL));
  h = mix(h, __atomic_fetch_or(&x, 0xf0, __ATOMIC_SEQ_CST)); h = mix(h, __atomic_exchange_n(&x, 77, __ATOMIC_SEQ_CST)); u64 e = 77; h = mix(h, __atomic_compare_exchange_n(&x, &e, 9, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST));
  e = 5; h = mix(h, __atomic_compare_exchange_n(&x, &e, 10, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)); h = mix(h, e); __atomic_store_n(&y, 6, __ATOMIC_RELEASE); h = mix(h, __atomic_fetch_and(&y, 3, __ATOMIC_SEQ_CST)); __atomic_thread_fence(__ATOMIC_SEQ_CST);
  return mix(h, x + y);
}

u64 xcheck(u64 which, u64 seed) {
  switch (which) {
  case 0: return int8(seed); case 1: return int16(seed); case 2: return int32(seed); case 3: return int64(seed);
  case 4: return bits(seed); case 5: return doubles(seed);
  case 6: { struct big b = fill(seed); struct mid m = { 2.5, 7 }; return use(b, m, (u8)seed, (s16)(seed >> 9), 1.25, 3.5f); }
  case 7: return odd(41, seed);
  case 8: { u64 h = seed; for (u32 k = 0; k < 12; k++) h = mix(h, sw(k, h)); return mix(sw(900, h), sw(100000, h)); }
  case 9: return table[seed & 3](seed) ^ atomics(seed);
  default: return 0;
  }
}

#ifdef HOST
#include <stdio.h>
int main(void) { for (u64 w = 0; w < 10; w++) for (u64 s = 1; s <= 4; s++) printf("%llx\n", xcheck(w, s * 0x9e3779b97f4a7c15ull)); }
#endif
