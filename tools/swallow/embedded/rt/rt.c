// What test/embedded's programs need of a C library and of Embedded Swift's platform
// (swift/EmbeddedPlatform.h), on Linux's system calls alone. swiftc's build of a test and
// silroute's are linked with the same object, so a difference is never the runtime's. Weak:
// some tests bring a malloc or putchar of their own.
#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define W __attribute__((weak))
long rt_syscall(long n, ...);
#define CALL(n, a, b, c) rt_syscall(n, (long)(a), (long)(b), (long)(c), 0L, 0L, 0L)

int errno;
struct FILE { int fd; int n; char buf[1024]; };
static struct FILE out = { 1 }, err = { 2 };
FILE *stdout = &out, *stderr = &err;

W void *memcpy(void *d, const void *s, size_t n) { void *r = d; __asm__ volatile("rep movsb" : "+D"(d), "+S"(s), "+c"(n) :: "memory"); return r; }
W void *memset(void *d, int c, size_t n) { void *r = d; __asm__ volatile("rep stosb" : "+D"(d), "+c"(n) : "a"(c) : "memory"); return r; }
W void *memmove(void *d, const void *s, size_t n) {
  if ((uintptr_t)d - (uintptr_t)s >= n) return memcpy(d, s, n);
  volatile char *p = d; const volatile char *q = s;
  while (n--) p[n] = q[n];
  return d;
}
W int memcmp(const void *a, const void *b, size_t n) {
  const volatile unsigned char *p = a, *q = b;
  for (; n--; p++, q++) if (*p != *q) return *p - *q;
  return 0;
}
W size_t strlen(const char *s) { size_t n = 0; while (((const volatile char *)s)[n]) n++; return n; }

W int fflush(FILE *f) {
  if (!f) { fflush(&out); return fflush(&err); }
  for (int at = 0; at < f->n;) { long k = CALL(1, f->fd, f->buf + at, f->n - at); if (k <= 0) break; at += (int)k; }
  f->n = 0;
  return 0;
}
static int to(FILE *f, int c) { f->buf[f->n++] = (char)c; if (f->n == sizeof f->buf || c == '\n' || f == &err) fflush(f); return (unsigned char)c; }
W int fputc(int c, FILE *f) { return to(f, c); }
W int putc(int c, FILE *f) { return to(f, c); }
W int putchar_unlocked(int c) { return to(&out, c); }
W int putchar(int c) { return to(&out, c); }
W int fputs(const char *s, FILE *f) { while (*s) to(f, *s++); return 0; }
W int puts(const char *s) { fputs(s, &out); to(&out, '\n'); return 0; }
W size_t fwrite(const void *p, size_t size, size_t n, FILE *f) { for (size_t k = 0; k < size * n; k++) to(f, ((const char *)p)[k]); return n; }
W long write(int fd, const void *p, size_t n) { return CALL(1, fd, p, n); }

W int vfprintf(FILE *f, const char *s, va_list a) {
  for (; *s; s++) {
    if (*s != '%') { to(f, *s); continue; }
    int left = 0, zero = 0, width = 0, big = 0, digits = -1;
    for (s++;; s++) { if (*s == '-') left = 1; else if (*s == '0') zero = 1; else break; }
    for (; *s >= '0' && *s <= '9'; s++) width = width * 10 + *s - '0';
    if (*s == '.') { s++; if (*s == '*') { digits = va_arg(a, int); s++; } else for (digits = 0; *s >= '0' && *s <= '9'; s++) digits = digits * 10 + *s - '0'; }
    for (; *s == 'l' || *s == 'z' || *s == 't' || *s == 'j'; s++) big = 1;
    char b[24]; const char *t = b; int n = 0;
    if (*s == 's') { t = va_arg(a, const char *); if (!t) t = "(null)"; while ((digits < 0 || n < digits) && t[n]) n++; }
    else if (*s == 'c') b[n++] = (char)va_arg(a, int);
    else if (*s == '%') b[n++] = '%';
    else {
      unsigned long v; int base = 10, neg = 0;
      if (*s == 'd' || *s == 'i') { long x = big ? va_arg(a, long) : va_arg(a, int); neg = x < 0; v = neg ? 0ul - (unsigned long)x : (unsigned long)x; }
      else if (*s == 'u') v = big ? va_arg(a, unsigned long) : va_arg(a, unsigned);
      else if (*s == 'x' || *s == 'X') { base = 16; v = big ? va_arg(a, unsigned long) : va_arg(a, unsigned); }
      else if (*s == 'p') { base = 16; v = va_arg(a, unsigned long); }
      else { fputs("[printf: unknown conversion]", f); continue; }
      int k = sizeof b;
      do b[--k] = "0123456789abcdef0123456789ABCDEF"[v % (unsigned)base + (*s == 'X' ? 16 : 0)]; while (v /= (unsigned)base);
      if (*s == 'p') { b[--k] = 'x'; b[--k] = '0'; }
      if (neg) b[--k] = '-';
      t = b + k; n = (int)sizeof b - k;
    }
    if (!left) for (int k = n; k < width; k++) to(f, zero ? '0' : ' ');
    for (int k = 0; k < n; k++) to(f, t[k]);
    if (left) for (int k = n; k < width; k++) to(f, ' ');
  }
  return 0;
}
W int printf(const char *s, ...) { va_list a; va_start(a, s); int r = vfprintf(&out, s, a); va_end(a); return r; }
W int vprintf(const char *s, va_list a) { return vfprintf(&out, s, a); }
W int fprintf(FILE *f, const char *s, ...) { va_list a; va_start(a, s); int r = vfprintf(f, s, a); va_end(a); return r; }

W void exit(int code) { fflush(0); for (;;) CALL(231, code, 0, 0); }
W void _exit(int code) { for (;;) CALL(231, code, 0, 0); }
W void abort(void) { fflush(0); __builtin_trap(); }

// First fit over a list of free blocks: the size, then the block, 16 bytes aligned.
struct block { size_t size; struct block *next; };
static struct block *unused;
static char *at, *end;
static void *take(size_t n) {
  n = (n + 15) & ~(size_t)15; if (!n) n = 16;
  for (struct block **p = &unused; *p; p = &(*p)->next) if ((*p)->size >= n) { struct block *b = *p; *p = b->next; return b + 1; }
  if ((size_t)(end - at) < n + 16 || !at) {
    size_t m = n + 16 > 1 << 20 ? n + 16 : 1 << 20;
    long p = rt_syscall(9, 0L, (long)m, 3L, 0x22L, -1L, 0L);
    if (p < 0 && p > -4096) { errno = ENOMEM; return 0; }
    at = (char *)p; end = at + m;
  }
  struct block *b = (struct block *)at;
  at += n + 16; b->size = n;
  return b + 1;
}
W void *malloc(size_t n) { return take(n); }
W void free(void *p) { if (!p) return; struct block *b = (struct block *)p - 1; b->next = unused; unused = b; }
W void *calloc(size_t a, size_t b) { void *p = malloc(a * b); if (p) memset(p, 0, a * b); return p; }
W int posix_memalign(void **out, size_t alignment, size_t n) {
  if (alignment <= 16) { *out = malloc(n); return *out ? 0 : ENOMEM; }
  // The header moves with the block: what is before it is lost.
  char *p = malloc(n + alignment + 16); if (!p) return ENOMEM;
  char *q = (char *)(((uintptr_t)p + 15 + alignment) & ~(uintptr_t)(alignment - 1));
  ((struct block *)q - 1)->size = n & ~(size_t)15;
  *out = q;
  return 0;
}
W void *aligned_alloc(size_t alignment, size_t n) { void *p = 0; return posix_memalign(&p, alignment, n) ? 0 : p; }
W long getrandom(void *p, size_t n, unsigned flags) { return CALL(318, p, n, flags); }
W void arc4random_buf(void *p, size_t n) { while (n) { long k = getrandom(p, n, 0); if (k <= 0) abort(); p = (char *)p + k; n -= (size_t)k; } }

// Rounding, for swiftc's build: ours has it inline.
static double whole(double x) { return x > -4503599627370496.0 && x < 4503599627370496.0 ? __builtin_copysign((double)(long)x, x) : x; }
W double trunc(double x) { return whole(x); }
W double floor(double x) { double t = whole(x); return t > x ? t - 1 : t; }
W double ceil(double x) { double t = whole(x); return t < x ? __builtin_copysign(t + 1, x) : t; }
W double round(double x) { double t = whole(x), d = x - t; return d >= 0.5 ? t + 1 : d <= -0.5 ? t - 1 : t; }
W double rint(double x) {
  double big = __builtin_copysign(4503599627370496.0, x);
  if (!(x > -4503599627370496.0 && x < 4503599627370496.0)) return x;
  volatile double t = x + big;
  return __builtin_copysign(t - big, x);
}
W double nearbyint(double x) { return rint(x); }
W double roundeven(double x) { return rint(x); }
W float truncf(float x) { return (float)trunc(x); }
W float floorf(float x) { return (float)floor(x); }
W float ceilf(float x) { return (float)ceil(x); }
W float roundf(float x) { return (float)round(x); }
W float rintf(float x) { return (float)rint(x); }
W float nearbyintf(float x) { return (float)rint(x); }
W float roundevenf(float x) { return (float)rint(x); }

// swift/EmbeddedPlatform.h, as the POSIX platform has it.
W void *_swift_allocate(size_t alignment, size_t size, unsigned long flags) {
  void *p = 0;
  if (posix_memalign(&p, alignment < sizeof p ? sizeof p : alignment, size)) return 0;
  if (flags & 1) memset(p, 0, size);
  return p;
}
W void _swift_deallocate(void *p, size_t alignment, size_t size, unsigned long flags) { free(p); }
W void *_swift_typedAllocate(size_t size, size_t alignment, unsigned long flags, unsigned long type) { return _swift_allocate(alignment ? alignment : 16, size, flags); }
W void _swift_typedDeallocate(void *p, size_t size, size_t alignment, unsigned long flags, unsigned long type) { free(p); }
W void _swift_lockStandardOutput(void) {}
W void _swift_unlockStandardOutput(void) {}
W size_t _swift_writeToStandardOutput(const unsigned char *p, size_t n) { for (size_t k = 0; k < n; k++) putchar(p[k]); return n; }
static const char *const kinds[] = { "Fatal error", "Precondition failed", "Assertion failed" };
static void text(const char *s, size_t n) { while (n--) putchar(*s++); }
W void _swift_reportError(const unsigned char *m, size_t n, unsigned long flags) {
  const char *k = kinds[(flags & 255) < 3 ? flags & 255 : 0];
  text(k, strlen(k)); if (m && n) { text(": ", 2); text((const char *)m, n); } putchar('\n');
}
W void _swift_reportErrorAt(const unsigned char *m, size_t n, const unsigned char *file, size_t fn, size_t line, unsigned long flags) {
  char b[24]; int k = sizeof b;
  do b[--k] = (char)('0' + line % 10); while (line /= 10);
  text((const char *)file, fn); putchar(':'); text(b + k, sizeof b - (size_t)k); text(": ", 2);
  _swift_reportError(m, n, flags);
}
W void _swift_generateRandom(void *p, size_t n) { arc4random_buf(p, n); }
W void _swift_generateRandomHashSeed(void *p, size_t n) { arc4random_buf(p, n); }
// One thread. The first word of a mutex: 1 while it is locked; a recursive one counts.
W void _swift_mutex_init(void *m, unsigned long flags) { ((long *)m)[0] = 0; ((long *)m)[1] = (long)(flags & 1); }
W void _swift_mutex_destroy(void *m) { if (((long *)m)[1] && *(long *)m) __builtin_trap(); }
W void _swift_mutex_lock(void *m) { if (*(long *)m) __builtin_trap(); *(long *)m = 1; }
W void _swift_mutex_unlock(void *m) { if (((long *)m)[1] && !*(long *)m) __builtin_trap(); *(long *)m = 0; }
W long _swift_mutex_tryLock(void *m) { if (*(long *)m) return 0; *(long *)m = 1; return 1; }
W void _swift_mutexRecursive_init(void *m, unsigned long flags) { *(long *)m = 0; }
W void _swift_mutexRecursive_destroy(void *m) {}
W void _swift_mutexRecursive_lock(void *m) { ++*(long *)m; }
W void _swift_mutexRecursive_unlock(void *m) { --*(long *)m; }
static void *tls[8];
W void _swift_tls_init(long key, void (*d)(void *)) {}
W void *_swift_tls_get(long key) { return tls[key & 7]; }
W void _swift_tls_set(long key, void *v) { tls[key & 7] = v; }
W long _swift_thread_isMain(void) { return 1; }
W void _swift_exit(int code) { exit(code); }
W uintptr_t __stack_chk_guard = 0x5afe5afe5afe5a00;
W void __stack_chk_fail(void) { abort(); }
