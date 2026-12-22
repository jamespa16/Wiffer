// Runs the jobs that tests/qemu_tests.swift links in, and prints a hash of
// what each leaves behind; then the C-interoperability functions and the
// machine operations, checked here. Output goes to QEMU's debug console.
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned u32; typedef unsigned long long u64;
struct job { u64 fn, a, b, c, arena; };
extern struct job jobs[]; extern u64 job_count; extern u8 arenas[];
extern u64 run_one(u64 fn, u8 *arena, u64 a, u64 b, u64 c, u64 *result);
extern void on_ud(void), on_fault(void);
extern u64 c_direct(u64), c_through(u64);
extern u64 machine_ops(u64 *out, u64 finish, u64 stack);
#define SIZE 1024
static u8 arena[SIZE] __attribute__((aligned(4096)));
static u64 out[64] __attribute__((aligned(64)));
static u8 other_stack[16384] __attribute__((aligned(16)));
static struct { u16 lo, sel, flags, mid; u32 hi, zero; } idt[256];

void *memcpy(void *d, const void *s, unsigned long n) { u8 *p = d; const u8 *q = s; while (n--) *p++ = *q++; return d; }
void *memset(void *d, int c, unsigned long n) { u8 *p = d; while (n--) *p++ = (u8)c; return d; }

static void outb(u16 p, u8 v) { __asm__ volatile("outb %0, %1" :: "a"(v), "Nd"(p)); }
static void put(char c) { outb(0xe9, (u8)c); }
static void say(const char *s) { while (*s) put(*s++); }
static void hex(u64 v) { for (int i = 60; i >= 0; i -= 4) put("0123456789abcdef"[v >> i & 15]); }
static void quit(void) { outb(0xf4, 0x10); for (;;) __asm__ volatile("hlt"); }
void fault(u64 a, u64 b, u64 cr2) { say("FAULT "); hex(a); put(' '); hex(b); put(' '); hex(cr2); put('\n'); quit(); }

static void check(int ok, const char *what) { say(ok ? "M ok " : "M bad "); say(what); put('\n'); }
static u64 msr(u32 n) { u32 a, d; __asm__ volatile("rdmsr" : "=a"(a), "=d"(d) : "c"(n)); return (u64)d << 32 | a; }
#define REG(name) ({ u64 v; __asm__ volatile("mov %%" name ", %0" : "=r"(v)); v; })

static void finish(u64 arg) {
  u64 rsp = (u64)__builtin_frame_address(0);
  check(arg == 0x1234567890ull, "switchstack argument");
  check(rsp > (u64)other_stack && rsp <= (u64)other_stack + sizeof other_stack && rsp % 16 == 0, "switchstack stack");
  u32 a, b, c, d; __asm__ volatile("cpuid" : "=a"(a), "=b"(b), "=c"(c), "=d"(d) : "a"(1), "c"(0));
  struct { u16 n; u64 p; } __attribute__((packed)) g, i; __asm__ volatile("sgdt %0\nsidt %1" : "=m"(g), "=m"(i));
  u16 *w = (u16 *)&out[20];
  check(out[0] == REG("cr0"), "cr0"); check(out[1] == REG("cr3"), "cr3"); check(out[2] == REG("cr4"), "cr4"); check(out[3] == REG("cr2"), "cr2");
  check(out[4] == msr(0xC0000080), "rdmsr"); check(out[5] == a && out[7] == c && out[8] == d, "cpuid"); (void)b;
  check(out[9] < out[10] && out[10] - out[9] < 1ull << 40, "rdtsc");
  check(out[11] == 0xfeedface12345678ull, "wrmsr and %gs"); check(out[12] == 0x1f80, "mxcsr");
  check((out[13] & 0x200) == 0x200 && (out[14] & 0x200) == 0, "sti, cli, flags");
  check(out[15] == 8 && out[16] == 16 && out[17] == 0, "cs, ss, tr"); check(out[18] == 0x80000000u, "outl, inl"); check(out[19] == 0x8086, "inw");
  check(w[0] == g.n && *(u64 *)&w[1] == g.p, "sgdt"); w = (u16 *)&out[24]; check(w[0] == i.n && *(u64 *)&w[1] == i.p, "sidt");
  check(out[28] == 1 && out[29] == 1, "rdrand, rdseed"); check(out[30] == 0xe9, "inb"); check(out[31] == 0x99, "swapgs");
  say("DONE\n");
  quit();
}

void driver(void) {
  outb(0x21, 0xff); outb(0xa1, 0xff);
  for (int v = 0; v < 256; v++) {
    u64 h = v == 6 ? (u64)on_ud : (u64)on_fault;
    idt[v].lo = (u16)h; idt[v].sel = 8; idt[v].flags = 0x8e00; idt[v].mid = (u16)(h >> 16); idt[v].hi = (u32)(h >> 32);
  }
  struct { u16 n; u64 p; } __attribute__((packed)) r = { sizeof idt - 1, (u64)idt };
  __asm__ volatile("lidt %0" :: "m"(r));
  say("START\n");
  for (u64 k = 0; k < job_count; k++) {
    struct job *j = &jobs[k];
    u64 result = 0, h = 0xcbf29ce484222325ull;
    memcpy(arena, arenas + j->arena, SIZE);
    u64 how = run_one(j->fn, arena, j->a, j->b, j->c, &result);
    if (how == 1) result = 0;
    for (int i = 0; i < SIZE; i++) h = (h ^ arena[i]) * 0x100000001b3ull;
    put('J'); put('0' + (char)how); put(' '); hex(result); put(' '); hex(h); put('\n');
  }
  int same = 1;
  for (u64 k = 0, x = 1; k < 200; k++) { if (c_direct(x) != c_through(x)) same = 0; x = x * 0x9e3779b97f4a7c15ull + 77; }
  check(same, "C calls both ways");
  __asm__ volatile("wrmsr" :: "c"(0xC0000102), "a"(0), "d"(0));
  machine_ops(out, (u64)finish, (u64)other_stack + sizeof other_stack);
  say("machine_ops returned\n");
  quit();
}
