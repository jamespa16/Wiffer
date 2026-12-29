# Bugs

Findings from a review on 2026-11-28 at commit `51eb989`. Line numbers refer to
that commit. All twelve were fixed on 2026-11-28; each entry keeps the original
finding and ends with what changed and what is still open.

The combined fixes passed `./run.sh --test` (BIOS, TCG) and
`./run.sh --test --uefi --kvm` (587 PASS, 0 FAIL; selftest 883 passed in both),
`./run.sh --test262-qemu --kvm` (3099 passed, 0 failed), and the host tests for
http, fetch, js-web, browser, x509 and tls. Other host tests and the full host
test262 were not run.

**Confirmed by** says how each bug was checked:

- **QEMU**: reproduced on a scratch copy of the tree, `-smp 4`.
- **Host test**: reproduced with a temporary test against the libraries.
- **Code reading**: not run.

The column and the "Observed" notes describe the original review.

| # | Severity | Bug | Confirmed by | Status |
|---|---|---|---|---|
| 1 | Critical | Window resize through an inherited fd exposes another process's memory | QEMU | Fixed |
| 2 | High | Seek past the end, then write, halts the machine | QEMU | Fixed |
| 3 | High | A huge `unmap` ties up a CPU | QEMU | Fixed |
| 4 | High | Redirects forward credentials and custom headers to the new host | Host test | Fixed |
| 5 | Medium | `POST` is resent after a dropped keep-alive connection | Host test | Fixed |
| 6 | Medium | A truncated TLS response is accepted as complete | Code reading | Fixed |
| 7 | Low–Medium | A wildcard certificate passes an excluded name constraint | Host test | Fixed |
| 8 | Low | `HEAD`/`304` with `Content-Encoding` fails | Host test | Fixed |
| 9 | Low | `POST` doesn't invalidate the cached `GET` | Host test | Fixed |
| 10 | Low | File writes are dropped silently at close | Code reading | Fixed |
| 11 | Low | DHCP can stay in "requesting" forever | Code reading | Fixed |
| 12 | Low | Spoofed loopback and own-address packets are accepted | Code reading | Fixed |

---

## Kernel

### 1. Window resize through an inherited fd exposes another process's memory

**Critical.** `window_user.swift:534` (`sysWinResize`), `:333` (`adoptSize`),
`:376` (`destroy`)

A window fd can be passed to a child through `spawn`. `sysWinResize` doesn't
check that the caller owns the window, so the child can resize it:

- `adoptSize` reserves an address in the **child's** region list and maps the new
  buffer there in the **parent's** page tables.
- It unmaps the old buffer from the parent's address space and frees the frames.
- There is no TLB shootdown. A parent running on another CPU keeps its stale
  mapping to the freed frames.

**Observed** (both of two runs): the parent read the child's newly allocated
memory through its old window pointer, then wrote to it, and the child saw the
write. Freed frames can be reused by anything, so kernel memory is probably
exposed too (not tested).

**Reproduce:**

1. Parent creates a 100x100 window and writes to the buffer.
2. Parent spawns a child with the window fd as its stdin.
3. Parent reads the old buffer address in a loop, making no blocking calls.
4. Child maps 16 MiB (so its next address is free in the parent too; without
   this the resize returns `ENOMEM`), then calls `winResize(0, 300, 300, &info)`.
5. Child maps 1 MiB and fills it with a marker. The parent sees the marker.

**Related, from code reading:** if the child closes the last reference to the
window, `destroy` unmaps and frees the parent's buffer from another CPU, also
without a shootdown. A resize by the child also edits the parent's page tables
with no lock.

**Suggested fix:** reject `winResize` (and probably `winPresent` and
`winSetTitle`) unless the caller is the owning process. For the last-close case,
do a TLB shootdown, or don't free the frames until the owning address space is no
longer live on any CPU. An owner check alone doesn't cover that case.

**Fixed.** Present, resize and set-title return `EPERM` unless the caller owns
the window, so only the owner's own thread edits its page tables. When anyone
else closes the window last (including the owner exiting), the mapping stays and
the frames are freed with the owner's address space, so no shootdown is needed.
Reproduced in QEMU before the fix, for both resize and last close.

Still open: a program that repeatedly passes windows to a child and closes its
own copy holds those buffers until it exits. A child holding the fd can still
read the owner's events.

### 2. Seek past the end, then write, halts the machine

**High.** `fileobject.swift:243` (`VFSFile.tryWrite`)

Any program can do this:

```swift
let f = try File.open("/bigfile", flags: OpenFlags.write | OpenFlags.create)
f.seek(1 << 30)
f.write([1])
```

The kernel allocates 1 GiB of zeros to fill the gap. The allocation fails and
`swift_allocObject` traps:

```
*** EXCEPTION 6: #UD invalid opcode ***
*** System halted. ***
```

The underlying problem is that running out of kernel memory is fatal, so
ordinary memory exhaustion (for example a program touching a very large mapping)
is a risk too. That case wasn't tested. Some raw allocations don't check for nil
at all: the compiled `Surface` initializer writes through the result unchecked,
and address 0 is mapped.

**Suggested fix:** cap file size (and the gap a write may create) well below
available memory, and make large allocations in syscall paths fail with
`ENOSPC`/`ENOMEM`. Consider a per-process memory limit.

**Fixed.** Files are capped at a quarter of RAM, at most 1 GiB (`ENOSPC`).
Program-sized allocations leave a reserve of 1/16 of RAM, at least 8 MiB, and
fail with `ENOMEM`. One process may own the rest but a quarter of
it, at most 1 GiB. If the kernel
heap still runs out, it prints `KERNEL OUT OF MEMORY` and halts. The halt was
reproduced before the fix. A very large mapping did not halt the old kernel in
five runs.

Still open: the memory checks aren't atomic with the allocations they guard, and
cached `/disk` file contents are never evicted.

### 3. A huge `unmap` ties up a CPU

**High.** `process.swift:152` (`unmapRange`)

```swift
sysUnmap(1 << 39, 1 << 46)
```

The range passes validation, and `AddressSpace.unmap` then loops over 2^34
(about 17 billion) pages inside the kernel, where there is no preemption. The
call hadn't returned when the 45 s test timed out. `protectRange` (`:164`) also
walks page by page, though the range must be covered by regions.

**Suggested fix:** only walk the pages of regions inside the range, or skip
absent page-table subtrees.

**Fixed.** `unmap` and `protect` clip the range and skip absent page tables, so
the cost follows what is mapped. `protect` now rejects a range it can't fully
cover before changing anything. Not re-run against the old code during the
fix.

---

## Browser and libraries

### 4. Redirects forward credentials and custom headers to the new host

**High.** `lib/browser/http.swift:298` (`complete`)

`httpRedirectDecision` returns a `crossOrigin` flag, documented as "drop
Authorization-like headers". The transport ignores it.

**Observed:** a `PUT` to `evil.test` with `Authorization` and `X-Custom`,
answered with a 307 to `victim.test`, was repeated there as a `PUT` with both
headers and `victim.test`'s cookie.

**Also, from code reading:** the CORS layer (`lib/js-web/jsweb_fetch.swift`)
doesn't see the hop, so the redirected request gets no preflight. A page could
pass preflight on its own server and redirect a credentialed `PUT` to another
site (cross-site request forgery). The response is blocked, but the request has
already been sent.

**Suggested fix:** on a cross-origin redirect, drop `Authorization`, recompute
credentials, and for CORS requests apply the CORS checks (including preflight) to
each hop.

**Fixed.** The browser transport drops `Authorization`, `Cookie` and caller-set
headers (other than content negotiation) on a cross-origin redirect. This is
stricter than the Fetch standard. `fetch` and XHR follow redirects in the CORS
layer, with the checks, credentials and preflight applied to every hop.

Still open: there is no preflight cache and no `SameSite` support. A
`JSWebNetwork` that ignores `followRedirects = false` gets no per-hop checks.

### 5. `POST` is resent after a dropped keep-alive connection

**Medium.** `lib/browser/http.swift:225`, `:232`

If a reused connection closes before any response byte, the request is retried
whatever its method. `lib/http/pool.swift` says to retry only idempotent
requests.

**Observed:** the server received one `POST` twice.

**Suggested fix:** retry only idempotent methods.

**Fixed.** Only idempotent methods are retried.

Behaviour change: a `POST` on a stale keep-alive connection now fails, even if
the server never received it.

### 6. A truncated TLS response is accepted as complete

**Medium.** `lib/browser/stream.swift:73`, `lib/fetch/fetch.swift:142`

When the socket closes without `close_notify`, the TLS client moves to
`.closed` and `peerClosed` stays false. Neither caller checks it, so a response
delimited by connection close completes normally. Anyone able to close the
connection can cut such a response short, and the browser may cache the result.

**Suggested fix:** for close-delimited bodies over TLS, require `close_notify`
and otherwise report a truncation error.

**Fixed.** Both TLS readers report a close-delimited body without `close_notify`
as truncated, and it isn't cached. A connection reset after data counts the same.

### 7. A wildcard certificate passes an excluded name constraint

**Low–Medium.** `lib/x509/validate.swift:335` (`x509NameConstraintsAllow`)

A leaf's `*.example.com` is compared with the constraints as `example.com`. A CA
that permits `example.com` but excludes `secret.example.com` can therefore issue
`*.example.com`, which is then accepted for `secret.example.com`.

**Observed:** validation succeeded. `openssl verify` accepts the same chain, so
this is a strictness choice, but rejecting it is safer.

**Suggested fix:** reject a wildcard name if any excluded subtree falls within
what the wildcard can match.

**Fixed.** A wildcard is rejected if any name it can match is excluded.

### 8. `HEAD`/`304` with `Content-Encoding` fails

**Low.** `lib/browser/http.swift:285` (`complete`), `lib/fetch/fetch.swift:228`

A bodyless response is still passed to the inflater, which reports it as
truncated or corrupt. The browser fails on `HEAD`; `lib/fetch` fails on both
`HEAD` and `304`.

**Suggested fix:** skip decoding when the response has no body.

**Fixed.** An empty body is not decompressed.

### 9. `POST` doesn't invalidate the cached `GET`

**Low.** `lib/http/cache.swift:90` (`store`)

**Observed:** after a successful `POST`, a `GET` of the same URL returned the old
cached body.

**Suggested fix:** invalidate the URL after a successful unsafe method (RFC 9111
section 4.4).

**Fixed.** A 2xx or 3xx response to an unsafe method invalidates the URL, and
same-origin `Location` and `Content-Location` URLs.

---

## Smaller issues (code reading only)

### 10. File writes are dropped silently at close

**Low.** `fileobject.swift:300`, `:308`, `:311` (`VFSFile.lastClose`)

- If an open file is renamed before its last close, the path lookup fails and the
  written data is discarded.
- Errors from `vfs.write` (such as disk full) are swallowed, so `write` and
  `close` both report success.

**Fixed.** The write-back follows a renamed file, drops writes to a removed one,
and `close()` returns its errors.

Still open: errors are lost if a process exits without closing the file, or if
`dup2` closes the last descriptor.

### 11. DHCP can stay in "requesting" forever

**Low.** `net_dhcp.swift:205`

If neither ACK nor NAK arrives, the client resends the same request without limit
and never returns to discovery.

**Suggested fix:** restart discovery after a few attempts.

**Fixed.** After four unanswered requests the client returns to discovery,
keeping any fallback configuration. Renewing and rebinding already end on their
lease timers.

### 12. Spoofed loopback and own-address packets are accepted

**Low.** `net_stack.swift:593` (`handleIPv4`)

Packets from the network with a `127.x` source, or with the machine's own address
as source, aren't rejected.

**Suggested fix:** drop them when `local` is false.

**Fixed.** Packets from the network with a `127.x` source or destination, or
with the machine's own address as source, are dropped. A LAN host using the same
address as this machine is now ignored.

---

### 13. FAT32: a removed file's clusters can be freed before its entry is

**Low.** `fat32.swift` (`remove`). Found on 2026-12-21 by SH12's power-cut test, not
part of the review above. **Open.**

`remove` marks the directory entry deleted and then frees the clusters, with no flush
between the two. On a drive that reorders writes between flushes, a power cut can leave
an entry that points at free clusters. `wbuild install` still leaves a bootable entry
then, but fsck reports the file, and running the install again may not work.

---

## Not reviewed

The JavaScript engine, DOM, HTML/CSS/layout, image decoders, most of the GUI, SMP
boot and the disk driver. No entry here says anything about those areas.
