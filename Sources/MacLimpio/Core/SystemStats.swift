import Foundation
import Darwin
import AppKit

/// Lecturas de CPU y memoria directamente del kernel (mismo origen que el Monitor de Actividad).
enum SystemStats {
    struct CPUTicks {
        let user: UInt64, system: UInt64, idle: UInt64, nice: UInt64
        var busy: UInt64 { user + system + nice }
        var total: UInt64 { busy + idle }
    }

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        return CPUTicks(user: UInt64(t.0), system: UInt64(t.1), idle: UInt64(t.2), nice: UInt64(t.3))
    }

    /// Memoria en uso según el criterio del Monitor de Actividad: memoria de apps + residente + comprimida.
    static func memoryUsed() -> UInt64 {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let page = UInt64(vm_kernel_page_size)
        let appPages = UInt64(stats.internal_page_count) - min(UInt64(stats.purgeable_count), UInt64(stats.internal_page_count))
        return (appPages + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
    }

    static var memoryTotal: UInt64 { ProcessInfo.processInfo.physicalMemory }
}

/// Publica CPU, RAM y disco cada pocos segundos (lo usan el Resumen y la barra de menú).
@MainActor
final class SystemMonitor: ObservableObject {
    @Published var cpu: Double = 0
    @Published var memUsed: UInt64 = 0
    @Published var memTotal: UInt64 = SystemStats.memoryTotal
    @Published var disk = DiskInfo.current()

    private var last: SystemStats.CPUTicks?
    private var timer: Timer?

    var memFraction: Double { memTotal > 0 ? Double(memUsed) / Double(memTotal) : 0 }

    func start() {
        guard timer == nil else { return }
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }

    func update() {
        if let now = SystemStats.cpuTicks() {
            if let prev = last, now.total > prev.total {
                let busy = Double(now.busy - prev.busy)
                let total = Double(now.total - prev.total)
                cpu = max(0, min(1, busy / total))
            }
            last = now
        }
        memUsed = SystemStats.memoryUsed()
        disk = DiskInfo.current()
    }
}

/// Ejecuta comandos con privilegios de administrador.
/// macOS muestra su propio diálogo de contraseña; MacLimpio nunca ve la contraseña.
enum Admin {
    static func run(_ command: String, timeout: TimeInterval = 900) -> ShellResult {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return Shell.run("/usr/bin/osascript",
                         ["-e", "do shell script \"\(escaped)\" with administrator privileges"],
                         timeout: timeout)
    }

    static func wasCancelled(_ r: ShellResult) -> Bool {
        r.output.contains("-128") || r.output.lowercased().contains("canceled") || r.output.lowercased().contains("cancelado")
    }

    /// Comando de shell normal (sin privilegios).
    static func runUser(_ command: String, timeout: TimeInterval = 600) -> ShellResult {
        Shell.run("/bin/sh", ["-c", command], timeout: timeout)
    }
}

/// Elige una carpeta con el panel estándar de macOS.
@MainActor
func chooseFolder(title: String) -> URL? {
    let panel = NSOpenPanel()
    panel.title = title
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.directoryURL = FS.home
    return panel.runModal() == .OK ? panel.url : nil
}
