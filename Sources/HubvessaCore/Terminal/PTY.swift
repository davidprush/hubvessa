// One program on a terminal of its own. It is always ended and waited for, so none is left behind.
import Foundation

public final class PTY: @unchecked Sendable {
    public let pid: pid_t
    private let fd: Int32, lock = NSLock(), reading = DispatchQueue(label: "hubvessa.terminal.read"), writing = DispatchQueue(label: "hubvessa.terminal.write")
    private let source: any DispatchSourceRead, output: @Sendable ([UInt8]) -> Void
    private let shut = Flag()
    private var gone = false, stopping = false

    /// output and ended are called on a queue of the terminal's own. The next output waits until output returns, so a flood can't pile up.
    public init(_ l: TerminalLaunch, columns: Int, rows: Int, output: @escaping @Sendable ([UInt8]) -> Void, ended: @escaping @Sendable (Int32) -> Void) throws {
        // Everything the new process needs is made before the fork. After it, only calls that are safe there are used.
        func list(_ s: [String]) -> UnsafeMutablePointer<UnsafeMutablePointer<CChar>?> { let p = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: s.count + 1); for (i, x) in s.enumerated() { p[i] = strdup(x) }; p[s.count] = nil; return p }
        func free(_ p: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) { var i = 0; while let x = p[i] { Darwin.free(x); i += 1 }; p.deallocate() }
        let path = strdup(l.path)!, folder = strdup(l.folder)!, arguments = list([l.path] + l.arguments), environment = list(l.environment.map { "\($0.key)=\($0.value)" }.sorted())
        defer { Darwin.free(path); Darwin.free(folder); free(arguments); free(environment) }
        let files = min(getdtablesize(), 8192)
        var size = winsize(ws_row: UInt16(clamping: rows), ws_col: UInt16(clamping: columns), ws_xpixel: 0, ws_ypixel: 0), at: Int32 = -1
        let child = forkpty(&at, nil, nil, &size)
        if child == 0 {
            var i: Int32 = 3; while i < files { close(i); i += 1 }
            i = 1; while i < 32 { signal(i, SIG_DFL); i += 1 }
            var none = sigset_t(); sigemptyset(&none); sigprocmask(SIG_SETMASK, &none, nil)
            var t = termios(); if tcgetattr(0, &t) == 0 { t.c_iflag |= tcflag_t(IUTF8); tcsetattr(0, TCSANOW, &t) }
            if chdir(folder) != 0 { chdir("/") }
            execve(path, arguments, environment); _exit(127)
        }
        guard child > 0 else { throw HubError("A terminal could not be opened. \(String(cString: strerror(errno)))") }
        let open = at; pid = child; fd = open; self.output = output
        _ = fcntl(at, F_SETFD, FD_CLOEXEC); _ = fcntl(at, F_SETFL, fcntl(at, F_GETFL) | O_NONBLOCK)
        source = DispatchSource.makeReadSource(fileDescriptor: at, queue: reading)
        source.setEventHandler { [weak self] in self?.drain() }
        // The number is given back only after the last read and write.
        source.setCancelHandler { [shut, writing, lock] in writing.async { lock.withLock { shut.set(); close(open) } } }
        source.resume()
        let watch = Thread { [weak self] in
            var info = siginfo_t(); while waitid(P_PID, id_t(child), &info, WEXITED | WNOWAIT) != 0, errno == EINTR {}
            // Waited for under the lock, so a signal can never reach another process that got the same number.
            func collect() -> Int32 { var s: Int32 = 0; while waitpid(child, &s, 0) < 0, errno == EINTR {}; return s }
            guard let self else { _ = collect(); return }
            let status = self.lock.withLock { let s = collect(); self.gone = true; return s }
            self.reading.async { self.drain(); self.source.cancel(); ended(Self.code(status)) }
        }
        watch.stackSize = 512 << 10; watch.start()
    }
    deinit { if !gone { Self.end(pid, fd, SIGHUP) }; if !source.isCancelled { source.cancel() } }

    private static func code(_ s: Int32) -> Int32 { s & 0x7f == 0 ? s >> 8 & 0xff : 128 + (s & 0x7f) }
    private func drain() {
        var got: [UInt8] = [], b = [UInt8](repeating: 0, count: 16 << 10)
        while got.count < 64 << 10 {
            let n = read(fd, &b, b.count)
            if n > 0 { got += b[0..<n]; continue }
            if n < 0, errno == EINTR { continue }
            if n == 0 || errno != EAGAIN { if !source.isCancelled { source.cancel() } }
            break
        }
        if !got.isEmpty { output(got) }
    }
    public var running: Bool { lock.withLock { !gone } }
    /// True when no command is running in front of the shell. Unknown counts as true.
    public var shellInFront: Bool { lock.withLock { guard !gone, !shut.on else { return false }; let f = tcgetpgrp(fd); return f <= 0 || f == pid } }

    public func write(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        writing.async { [self] in
            var at = 0
            while at < bytes.count {
                guard lock.withLock({ !gone && !shut.on && !stopping }) else { return }
                let n = bytes[at...].withUnsafeBytes { Darwin.write(fd, $0.baseAddress, min($0.count, 512)) }
                if n > 0 { at += n } else if n < 0, errno == EAGAIN || errno == EINTR { var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0); poll(&p, 1, 50); if errno == EAGAIN { usleep(2000) } } else { return }
            }
        }
    }
    public func resize(columns: Int, rows: Int) {
        lock.withLock { guard !gone, !shut.on else { return }; var s = winsize(ws_row: UInt16(clamping: rows), ws_col: UInt16(clamping: columns), ws_xpixel: 0, ws_ypixel: 0); _ = ioctl(fd, TIOCSWINSZ, &s) }
    }

    /// Tells the shell and what runs in it that the terminal is gone, then insists.
    private static func end(_ pid: pid_t, _ fd: Int32, _ s: Int32) { let f = tcgetpgrp(fd); if f > 0, f != pid { killpg(f, s) }; killpg(pid, s); kill(pid, s) }
    private func signalAll(_ s: Int32) { lock.withLock { guard !gone, !shut.on else { return }; stopping = true; Self.end(pid, fd, s); if s == SIGHUP { Self.end(pid, fd, SIGCONT) } } }
    public func stop() {
        signalAll(SIGHUP)
        let q = DispatchQueue.global()
        q.asyncAfter(deadline: .now() + 0.5) { self.signalAll(SIGTERM) }; q.asyncAfter(deadline: .now() + 1.2) { self.signalAll(SIGKILL) }
    }
    /// For quitting: returns once the program is gone.
    public func stopAndWait() {
        signalAll(SIGHUP); let from = Date(); var step = 0
        while running, -from.timeIntervalSinceNow < 3 {
            usleep(5000); let t = -from.timeIntervalSinceNow
            if step == 0, t > 0.4 { step = 1; signalAll(SIGTERM) } else if step == 1, t > 0.9 { step = 2; signalAll(SIGKILL) }
        }
    }
}
