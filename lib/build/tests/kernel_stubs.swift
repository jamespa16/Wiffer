// What the kernel's ustar.swift needs, so that the tests can unpack our
// archives with the reader that will unpack them at boot.

enum FSError: Error, Equatable {
    case clash
    var message: String { "clash" }
}

final class FileSystem {
    var files: [String: [UInt8]] = [:]
    var directories: [String] = []

    static func components(_ path: String) -> [String] {
        path.split(separator: "/").filter { $0 != "." }.map { String($0) }
    }
    static func join(_ parts: [String]) -> String {
        var out = ""
        for p in parts { out += (out.isEmpty ? "" : "/") + p }
        return out
    }
    func mkdir(_ path: String, parents: Bool) throws(FSError) {
        if files[path] != nil { throw .clash }
        if !path.isEmpty && !directories.contains(path) { directories.append(path) }
    }
    func write(_ path: String, _ bytes: [UInt8]) throws(FSError) {
        if directories.contains(path) { throw .clash }
        files[path] = bytes
    }
    func read(_ path: String) throws(FSError) -> [UInt8] {
        guard let f = files[path] else { throw .clash }
        return f
    }
}

let vfs = FileSystem()

struct limine_file {
    var string: UnsafePointer<CChar>?
    var address: UnsafeRawPointer?
    var size: UInt64
}
struct LimineModulesStub {
    var modules: UnsafeMutablePointer<UnsafeMutablePointer<limine_file>?>?
    var module_count: UInt64
}
struct LimineRequestStub { var response: UnsafeMutablePointer<LimineModulesStub>? = nil }
let module_request = LimineRequestStub()
func putc(_ b: UInt8) {}
