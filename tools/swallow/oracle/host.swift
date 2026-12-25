// hosttest/host.h and what it includes, for the checker's comparison of the libraries' tests
// with swiftc (libtests.sh): declarations only, nothing here is ever run.
struct FILE {}
struct timeval { var tv_sec: Int = 0; var tv_usec: Int32 = 0 }
struct timespec { var tv_sec: Int = 0; var tv_nsec: Int = 0 }
typealias HostThread = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
var CLOCKS_PER_SEC: UInt { 1_000_000 }
var EOF: Int32 { -1 }
var SEEK_SET: Int32 { 0 }
var SEEK_END: Int32 { 2 }
var stdout: UnsafeMutablePointer<FILE>! { nil }
var stderr: UnsafeMutablePointer<FILE>! { nil }
var errno: Int32 { 0 }
@discardableResult func fopen(_ path: UnsafePointer<CChar>!, _ mode: UnsafePointer<CChar>!) -> UnsafeMutablePointer<FILE>! { nil }
@discardableResult func fclose(_ f: UnsafeMutablePointer<FILE>!) -> Int32 { 0 }
@discardableResult func fread(_ p: UnsafeMutableRawPointer!, _ size: Int, _ n: Int, _ f: UnsafeMutablePointer<FILE>!) -> Int { 0 }
@discardableResult func fwrite(_ p: UnsafeRawPointer!, _ size: Int, _ n: Int, _ f: UnsafeMutablePointer<FILE>!) -> Int { 0 }
@discardableResult func fgets(_ s: UnsafeMutablePointer<CChar>!, _ n: Int32, _ f: UnsafeMutablePointer<FILE>!) -> UnsafeMutablePointer<CChar>! { nil }
@discardableResult func fputs(_ s: UnsafePointer<CChar>!, _ f: UnsafeMutablePointer<FILE>!) -> Int32 { 0 }
@discardableResult func fflush(_ f: UnsafeMutablePointer<FILE>!) -> Int32 { 0 }
@discardableResult func fseek(_ f: UnsafeMutablePointer<FILE>!, _ n: Int, _ from: Int32) -> Int32 { 0 }
@discardableResult func ftell(_ f: UnsafeMutablePointer<FILE>!) -> Int { 0 }
@discardableResult func getenv(_ name: UnsafePointer<CChar>!) -> UnsafeMutablePointer<CChar>! { nil }
@discardableResult func setenv(_ name: UnsafePointer<CChar>!, _ value: UnsafePointer<CChar>!, _ over: Int32) -> Int32 { 0 }
@discardableResult func remove(_ path: UnsafePointer<CChar>!) -> Int32 { 0 }
@discardableResult func unlink(_ path: UnsafePointer<CChar>!) -> Int32 { 0 }
@discardableResult func rename(_ from: UnsafePointer<CChar>!, _ to: UnsafePointer<CChar>!) -> Int32 { 0 }
@discardableResult func gettimeofday(_ t: UnsafeMutablePointer<timeval>!, _ zone: UnsafeMutableRawPointer!) -> Int32 { 0 }
@discardableResult func memcmp(_ a: UnsafeRawPointer!, _ b: UnsafeRawPointer!, _ n: Int) -> Int32 { 0 }
@discardableResult func memcpy(_ a: UnsafeMutableRawPointer!, _ b: UnsafeRawPointer!, _ n: Int) -> UnsafeMutableRawPointer! { nil }
@discardableResult func memset(_ a: UnsafeMutableRawPointer!, _ b: Int32, _ n: Int) -> UnsafeMutableRawPointer! { nil }
@discardableResult func malloc(_ n: Int) -> UnsafeMutableRawPointer! { nil }
func free(_ p: UnsafeMutableRawPointer!) {}
@discardableResult func strlen(_ s: UnsafePointer<CChar>!) -> Int { 0 }
@discardableResult func strtod(_ s: UnsafePointer<CChar>!, _ end: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>!) -> Double { 0 }
@discardableResult func clock() -> UInt { 0 }
@discardableResult func time(_ t: UnsafeMutablePointer<Int>!) -> Int { 0 }
@discardableResult func getpid() -> Int32 { 0 }
func exit(_ code: Int32) -> Never { fatalError() }
func abort() -> Never { fatalError() }
@discardableResult func host_tcp_connect(_ port: Int32) -> Int32 { 0 }
@discardableResult func host_send(_ fd: Int32, _ p: UnsafeRawPointer!, _ n: Int) -> Int { 0 }
@discardableResult func host_recv(_ fd: Int32, _ p: UnsafeMutableRawPointer!, _ n: Int) -> Int { 0 }
func host_close(_ fd: Int32) {}
@discardableResult func host_popen(_ command: UnsafePointer<CChar>!) -> UnsafeMutablePointer<FILE>! { nil }
@discardableResult func host_pclose(_ f: UnsafeMutablePointer<FILE>!) -> Int32 { 0 }
@discardableResult func host_system(_ command: UnsafePointer<CChar>!) -> Int32 { 0 }
@discardableResult func host_run_with_stack(_ bytes: Int, _ fn: HostThread!, _ arg: UnsafeMutableRawPointer!) -> Int32 { 0 }
@discardableResult func host_thread_start(_ fn: HostThread!, _ arg: UnsafeMutableRawPointer!) -> UnsafeMutableRawPointer! { nil }
func host_thread_join(_ h: UnsafeMutableRawPointer!) {}
func host_sleep_ms(_ ms: Double) {}
@discardableResult func host_monotonic_ms() -> Double { 0 }
@discardableResult func host_shared_counter() -> UnsafeMutablePointer<Int>! { nil }
func host_shared_counter_free(_ p: UnsafeMutablePointer<Int>!) {}
@discardableResult func host_counter_next(_ p: UnsafeMutablePointer<Int>!) -> Int { 0 }
@discardableResult func host_counter_load(_ p: UnsafeMutablePointer<Int>!) -> Int { 0 }
@discardableResult func host_fork() -> Int32 { 0 }
func host_exit_now(_ code: Int32) {}
@discardableResult func host_wait_any(_ code: UnsafeMutablePointer<Int32>!) -> Int32 { 0 }
@discardableResult func host_ncpu() -> Int32 { 0 }
@discardableResult func host_wall_millis() -> Int { 0 }
func host_guard_start() {}
func host_guard_label(_ section: UnsafePointer<CChar>!) {}
func host_guard_finish() {}
@discardableResult func host_peak_rss_mb() -> Int { 0 }
// tools/wbuild/wbuild_host.h, for lib/build.
@discardableResult func wb_stat(_ path: UnsafePointer<CChar>!, _ size: UnsafeMutablePointer<Int>!) -> Int32 { 0 }
@discardableResult func wb_lstat(_ path: UnsafePointer<CChar>!, _ target: UnsafeMutablePointer<CChar>!, _ room: Int) -> Int32 { 0 }
@discardableResult func wb_opendir(_ path: UnsafePointer<CChar>!) -> UnsafeMutableRawPointer! { nil }
@discardableResult func wb_readdir(_ d: UnsafeMutableRawPointer!) -> UnsafePointer<CChar>! { nil }
func wb_closedir(_ d: UnsafeMutableRawPointer!) {}
@discardableResult func wb_spawn(_ argv: UnsafePointer<UnsafeMutablePointer<CChar>?>!, _ out: UnsafePointer<CChar>!, _ err: UnsafePointer<CChar>!) -> Int32 { 0 }
@discardableResult func wb_wait(_ status: UnsafeMutablePointer<Int32>!) -> Int32 { 0 }
@discardableResult func wb_millis() -> Int { 0 }
@discardableResult func wb_physical_mb() -> Int { 0 }
@discardableResult func wb_popen(_ command: UnsafePointer<CChar>!) -> UnsafeMutablePointer<FILE>! { nil }
@discardableResult func wb_pclose(_ f: UnsafeMutablePointer<FILE>!) -> Int32 { 0 }
@discardableResult func wb_mkdir(_ path: UnsafePointer<CChar>!) -> Int32 { 0 }
@discardableResult func wb_unlink(_ path: UnsafePointer<CChar>!) -> Int32 { 0 }
func wb_put(_ p: UnsafeRawPointer!, _ n: Int, _ error: Int32) {}
@discardableResult func chdir(_ path: UnsafePointer<CChar>!) -> Int32 { 0 }
func getcwd(_ p: UnsafeMutablePointer<CChar>!, _ n: Int) -> UnsafeMutablePointer<CChar>! { nil }
func strdup(_ s: UnsafePointer<CChar>!) -> UnsafeMutablePointer<CChar>! { nil }
@discardableResult func unsetenv(_ name: UnsafePointer<CChar>!) -> Int32 { 0 }
