"""Where a program in Wiffer spends its time, without help from the guest: QEMU's monitor stops
the machine, says where the busy CPU is and what is on its stack, and lets it go on.

The callers are guesses: there are no frame pointers, so each word on the stack that points
behind a call in the program counts as a caller, old ones that nobody overwrote included."""
import bisect
import re
import struct
import threading
import time
from collections import Counter


class Symbols:
    def __init__(self, paths):
        self.all, self.text = [], []
        for path in paths:
            with open(path, "rb") as f:
                b = f.read()
            at, n = struct.unpack_from("<Q", b, 40)[0], struct.unpack_from("<H", b, 60)[0]
            s = [struct.unpack_from("<IIQQQQIIQQ", b, at + 64 * k) for k in range(n)]
            for x in s:
                if x[2] & 4 and x[5]:
                    self.text.append((x[3], x[3] + x[5], b[x[4]:x[4] + x[5]]))
                if x[1] != 2:
                    continue
                names = s[x[6]][4]
                for i in range(x[5] // 24):
                    name, info, _, section, value, size = struct.unpack_from("<IBBHQQ", b, x[4] + 24 * i)
                    if section and info & 15 in (0, 2):
                        self.all.append((value, size, b[names + name:b.index(b"\0", names + name)].decode()))
        self.all.sort()
        self.at = [x[0] for x in self.all]

    def name(self, address):
        k = bisect.bisect_right(self.at, address) - 1
        return self.all[k][2] if k >= 0 and address < self.all[k][0] + max(self.all[k][1], 4096) else hex(address)

    def is_return(self, address):
        """Is there a call in front of this address?"""
        for lo, hi, code in self.text:
            if lo + 7 <= address < hi:
                c = code[address - lo - 7:address - lo]
                return c[2] == 0xE8 or any(c[7 - k] == 0xFF and (c[8 - k] >> 3) & 7 == 2 for k in (2, 3, 6, 7))
        return False


class Sampler:
    def __init__(self, session, every):
        self.s, self.every, self.samples, self.done = session, every, [], False
        self.start = time.time()
        self.thread = threading.Thread(target=self.run, daemon=True)
        self.thread.start()

    def run(self):
        while not self.done:
            time.sleep(self.every)
            t = time.time() - self.start
            try:
                self.s.monitor("stop")
                for cpu in re.split(r"CPU#", self.s.monitor("info registers -a"))[1:]:
                    halted = re.search(r"HLT=(\d)", cpu)
                    rip, rsp = re.search(r"RIP=([0-9a-f]+)", cpu), re.search(r"RSP=([0-9a-f]+)", cpu)
                    if not (halted and rip and rsp) or halted[1] == "1":
                        continue
                    self.s.monitor(f"cpu {int(cpu.split()[0])}")
                    words = [int(w, 16) for line in self.s.monitor(f"x /160gx 0x{rsp[1]}").splitlines()
                             for w in re.findall(r"0x([0-9a-f]{16})", line.partition(":")[2])]
                    self.samples.append((t, int(rip[1], 16), int(re.search(r"CPL=(\d)", cpu)[1]), words))
            finally:
                self.s.monitor("cont")

    def stop(self):
        self.done = True
        self.thread.join(60)

    def report(self, lines, programs, path, top=40):
        """By phase of the compile; `lines` are what SWALLOW_TIMES=1 printed."""
        symbols, end, phases = Symbols(programs), 0.0, []
        for x in lines:
            m = re.match(r"(.*): (\d+) ms, ", x)
            if m:
                end += int(m[2]) / 1000
                phases.append((end, m[1]))
        by = {}
        for t, rip, ring, words in self.samples:
            phase = next((n for e, n in phases if t < e), "after")
            by.setdefault(phase, []).append((rip, ring, words))
            by.setdefault("all", []).append((rip, ring, words))
        with open(path, "w") as f:
            for phase, all_ in by.items():
                leaf, callers = Counter(), Counter()
                for rip, ring, words in all_:
                    name = ("" if ring else "[kernel] ") + symbols.name(rip)
                    leaf[name] += 1
                    callers.update({name} | {symbols.name(w) for w in words if symbols.is_return(w)})
                kernel = sum(not r for _, r, _ in all_)
                f.write(f"== {phase}: {len(all_)} samples, {kernel} of them in the kernel\n")
                for title, c in (("there", leaf), ("on the stack", callers)):
                    f.write(f"-- {title}\n" + "".join(f"{100 * n / len(all_):5.1f}%  {name}\n" for name, n in c.most_common(top)))
        print(f"  samples: {len(self.samples)}, in {path}", flush=True)
