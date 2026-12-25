// Writing a file in a folder that is held open: new files under a hidden temporary name, and a swap that is checked on both sides.
// Every name is looked up in the open folder, never through a path, and no link is followed.
import Foundation

struct SystemError: LocalizedError { let code: Int32; init(_ c: Int32 = errno) { code = c }; var errorDescription: String? { String(cString: strerror(code)) } }
/// A name no longer leads to the file that was checked.
struct FileMoved: Error {}
/// Another file was swapped out by mistake and could not be put back yet. It is still there, under the temporary name.
struct FileStuck: Error {}
/// The disk cannot exchange two names in one step.
struct NoExchange: Error {}

/// Which file a name led to when it was checked, and its size and time, so a swap or a change since then is noticed.
public struct FileMark: Equatable, Sendable {
    let device: dev_t, inode: ino_t, size: off_t, sec: Int, nsec: Int
    init(_ s: stat) { device = s.st_dev; inode = s.st_ino; size = s.st_size; sec = s.st_mtimespec.tv_sec; nsec = s.st_mtimespec.tv_nsec }
}

enum SafeFiles {
    /// Opens a folder one step at a time from `root`, so no folder on the way can be a link. The caller closes it.
    static func folder(_ root: URL, _ parts: [String] = []) throws -> Int32 {
        var d = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard d >= 0 else { throw SystemError() }
        for p in parts {
            let next = openat(d, p, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC), e = errno
            close(d)
            guard next >= 0 else { throw SystemError(e) }
            d = next
        }
        return d
    }
    static func facts(_ dir: Int32, _ name: String) -> stat? { var s = stat(); return fstatat(dir, name, &s, AT_SYMLINK_NOFOLLOW) == 0 ? s : nil }
    /// True when the name still is this plain file, unchanged, and has no other name.
    static func holds(_ dir: Int32, _ name: String, _ m: FileMark) -> Bool { facts(dir, name).map { $0.st_mode & S_IFMT == S_IFREG && $0.st_nlink == 1 && FileMark($0) == m } ?? false }

    static func temp() -> String { ".hubvessa-\(UUID().uuidString.lowercased()).tmp" }
    static func isTemp(_ n: String) -> Bool { n.wholeMatch(of: /\.hubvessa-[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\.tmp/) != nil }
    static func temps(_ dir: Int32) -> [String] {
        let d = openat(dir, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard d >= 0 else { return [] }
        guard let list = fdopendir(d) else { close(d); return [] }; defer { closedir(list) }
        var names: [String] = []
        while let e = readdir(list) {
            let n = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { String(cString: $0) } }
            if isTemp(n) { names.append(n) }
        }
        return names
    }

    /// Every temporary file is tagged as it is made with its own name and file number. A file that was swapped in, or a copy,
    /// cannot carry a tag that fits, so only a file this helper made is ever taken for one.
    static let tag = "com.hubvessa.staging"
    private static func label(_ name: String, _ s: stat) -> Data { Data("\(name) \(s.st_ino)".utf8) }
    static func stamp(_ fd: Int32, _ name: String) { var s = stat(); if fstat(fd, &s) == 0 { let l = label(name, s); _ = l.withUnsafeBytes { fsetxattr(fd, tag, $0.baseAddress, l.count, 0, 0) } } }
    static func unstamp(_ fd: Int32) { _ = fremovexattr(fd, tag, 0) }
    static func attribute(_ fd: Int32, _ name: String) -> Data? {
        let n = fgetxattr(fd, name, nil, 0, 0, 0); guard n >= 0 else { return nil }
        var d = Data(count: n); let got = d.withUnsafeMutableBytes { fgetxattr(fd, name, $0.baseAddress, n, 0, 0) }
        return got == n ? d : nil
    }
    /// The access list and the attributes of the old file, without taking the tag off the new one.
    static func copyAttributes(_ from: Int32, _ to: Int32) {
        _ = fcopyfile(from, to, nil, copyfile_flags_t(COPYFILE_ACL))
        let n = flistxattr(from, nil, 0, 0); guard n > 0 else { return }
        var b = [CChar](repeating: 0, count: n); let got = flistxattr(from, &b, n, 0); guard got > 0 else { return }
        for name in b[..<got].split(separator: 0).map({ String(decoding: $0.map(UInt8.init(bitPattern:)), as: UTF8.self) }) where name != tag {
            if let v = attribute(from, name) { _ = v.withUnsafeBytes { fsetxattr(to, name, $0.baseAddress, v.count, 0, 0) } }
        }
    }

    /// Removes a temporary file if `mine` says this helper made it. A link, a file with a second name, another person's file and a
    /// file some helper still has locked are left alone.
    static func clear(_ dir: Int32, _ n: String, if mine: (Int32, stat) -> Bool) {
        let f = openat(dir, n, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard f >= 0 else { return }; defer { close(f) }
        var s = stat()
        guard fstat(f, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_uid == geteuid(), flock(f, LOCK_EX | LOCK_NB) == 0, mine(f, s), holds(dir, n, FileMark(s)) else { return }
        unlinkat(dir, n, 0)
    }
    static func tagged(_ fd: Int32, _ name: String, _ s: stat) -> Bool { attribute(fd, SafeFiles.tag) == label(name, s) }
    /// Removes temporary files left by a helper that was stopped, and nothing else that has such a name. A helper stopped before it
    /// could set the tag leaves an empty file. `empty` removes those too, where no file is ever exchanged.
    static func sweep(_ dir: Int32, empty: Bool = false) { for n in temps(dir) { clear(dir, n) { tagged($0, n, $1) || empty && $1.st_size == 0 } } }

    /// The facts and SHA-256 of a plain file with one name.
    static func sum(_ dir: Int32, _ name: String) -> (facts: stat, sha: String)? {
        let f = openat(dir, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard f >= 0 else { return nil }; defer { close(f) }
        var s = stat()
        guard fstat(f, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_nlink == 1, let d = try? FileHandle(fileDescriptor: f, closeOnDealloc: false).readToEnd() ?? Data() else { return nil }
        return (s, Checksum.of(d))
    }

    /// Exchanges two names in one step and follows no link. Returns 0 or the error number.
    typealias Swap = (_ dir: Int32, _ a: String, _ b: String) -> Int32
    static func swap(_ dir: Int32, _ a: String, _ b: String) -> Int32 { renameatx_np(dir, a, dir, b, UInt32(RENAME_SWAP | RENAME_NOFOLLOW_ANY)) == 0 ? 0 : errno }
    /// Exchanges two names, then checks that the file that came out is the one that was checked. If another file was put in place
    /// in the instant before the exchange, it is put back and nothing has changed. `b` is checked last, right before the exchange.
    static func exchange(_ dir: Int32, _ a: String, _ ma: FileMark, _ b: String, _ mb: FileMark, inWindow: () throws -> Void = {}, swap: Swap = SafeFiles.swap) throws {
        guard holds(dir, a, ma), holds(dir, b, mb) else { throw FileMoved() }
        try inWindow()
        let e = swap(dir, a, b)
        switch e {
        case 0: break
        case ENOTSUP, EOPNOTSUPP, EINVAL: throw NoExchange()
        case ELOOP, ENOENT: throw FileMoved()
        default: throw SystemError(e)
        }
        // The file that came out decides. Whatever is written to `b` from here on is a later edit, not one that was swapped away.
        if holds(dir, a, mb) { return }
        if holds(dir, b, ma), !putBack(dir, a, b, ma, swap) { throw FileStuck() }
        throw FileMoved()
    }
    /// Undoes an exchange that moved the wrong file: `ours` goes back under the temporary name and whatever is there comes back.
    static func putBack(_ dir: Int32, _ temp: String, _ name: String, _ ours: FileMark, _ swap: Swap = SafeFiles.swap) -> Bool {
        guard holds(dir, name, ours), swap(dir, temp, name) == 0 else { return false }
        if holds(dir, temp, ours) { return true }
        _ = swap(dir, temp, name); return false
    }
}

/// A new file under a hidden temporary name, locked while it is in use and removed unless it is put in place.
final class NewFile {
    let dir: Int32, temp: String, fd: Int32
    private var pending = true
    init(in dir: Int32, temp: String = SafeFiles.temp()) throws {
        // O_EXCL: a file or a link already waiting under this name is never opened, followed or removed.
        let f = openat(dir, temp, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard f >= 0 else { throw SystemError() }
        self.dir = dir; self.temp = temp; fd = f
        _ = flock(f, LOCK_EX | LOCK_NB); SafeFiles.stamp(f, temp)
    }
    deinit { discard(); close(fd) }
    func write(_ d: Data) throws {
        try d.withUnsafeBytes { b in
            var at = 0
            while at < b.count { let n = Darwin.write(fd, b.baseAddress! + at, b.count - at); if n < 0 { if errno == EINTR { continue }; throw SystemError() }; at += n }
        }
        guard fsync(fd) == 0 else { throw SystemError() }
    }
    func mark() throws -> FileMark { var s = stat(); guard fstat(fd, &s) == 0 else { throw SystemError() }; return FileMark(s) }
    /// Puts the finished file in place of `name`, all at once.
    func place(as name: String) throws {
        guard renameat(dir, temp, dir, name) == 0 else { throw SystemError() }
        pending = false; SafeFiles.unstamp(fd); _ = fsync(dir)
    }
    /// Leaves the file as a helper that is stopped here would. For the tests.
    func abandon() { pending = false; flock(fd, LOCK_UN) }
    /// Removes what is under the temporary name, if it is this file or the one it was exchanged with.
    func discard(or other: FileMark? = nil) {
        guard pending else { return }
        if let m = try? mark(), SafeFiles.holds(dir, temp, m) { unlinkat(dir, temp, 0) } else if let other, SafeFiles.holds(dir, temp, other) { unlinkat(dir, temp, 0) }
    }
}
