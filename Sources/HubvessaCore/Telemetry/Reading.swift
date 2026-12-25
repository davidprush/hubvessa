// What a Mac says about itself through macOS's own counters. No tool is started and nothing is changed.
import Foundation

public struct Reading: Codable, Equatable, Sendable {
    public var at: Double, cpu, memory: Double, memoryTotal, swap, swapTotal: Int
    public init(at: Double, cpu: Double, memory: Double, memoryTotal: Int, swap: Int, swapTotal: Int) { self.at = at; self.cpu = cpu; self.memory = memory; self.memoryTotal = memoryTotal; self.swap = swap; self.swapTotal = swapTotal }
    /// The agreed limit for HubMachine's swap.
    public static let cap = 2 << 30

    public static func swapNow() -> (used: Int, total: Int)? {
        var s = xsw_usage(), n = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &s, &n, nil, 0) == 0 ? (Int(s.xsu_used), Int(s.xsu_total)) : nil
    }
    private static func ticks() -> (busy: Double, all: Double) {
        var i = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n) } }
        guard ok == KERN_SUCCESS else { return (0, 0) }
        let t = i.cpu_ticks, busy = Double(t.0) + Double(t.1) + Double(t.3); return (busy, busy + Double(t.2))
    }
    private static func memoryNow() -> Double {
        var i = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(host, HOST_VM_INFO64, $0, &n) } }
        guard ok == KERN_SUCCESS else { return 0 }
        return Double(max(0, Int(i.internal_page_count) - Int(i.purgeable_count)) + Int(i.wire_count) + Int(i.compressor_page_count)) * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory)
    }
    /// Takes about a fifth of a second, the time the processors are watched.
    public static func now() -> Reading {
        let a = ticks(); usleep(200_000); let b = ticks(), s = swapNow() ?? (0, 0)
        return Reading(at: Date().timeIntervalSince1970, cpu: b.all > a.all ? min(1, max(0, (b.busy - a.busy) / (b.all - a.all))) : 0, memory: min(1, memoryNow()), memoryTotal: Int(ProcessInfo.processInfo.physicalMemory), swap: s.0, swapTotal: s.1)
    }
}
