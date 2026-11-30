import Foundation
import AppKit

struct ProcEntry {
    let pid: Int32
    let cpu: Double
    let memBytes: Int64
    let uid: UInt32
    let path: String
}

/// Procesos agrupados por app (p. ej. Chrome + todos sus «Helper»).
struct ProcessGroup: Identifiable {
    let id: String
    let name: String
    let appURL: URL?
    /// Ruta de la app o del ejecutable.
    let path: String
    var pids: [Int32]
    var cpu: Double
    var memBytes: Int64
    let uid: UInt32
    var isOwn: Bool { uid == getuid() }
    /// MacLimpio no se ofrece a cerrarse a sí misma.
    var isSelf: Bool { pids.contains(ProcessInfo.processInfo.processIdentifier) }

    /// Procesos internos de macOS que corren con tu usuario (loginwindow, launchd, cfprefsd…).
    /// Cerrarlos puede cerrar tu sesión o dejar el sistema inestable, así que no se ofrecen.
    /// Las apps de Apple de /System/Applications (Mail, Notas…) sí se pueden cerrar.
    var isSystemCritical: Bool {
        if path.hasPrefix("/System/Applications/") { return false }
        return ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) }
    }

    var canQuit: Bool { isOwn && !isSelf && !isSystemCritical }

    var user: String {
        if uid == getuid() { return NSUserName() }
        if uid == 0 { return "sistema (root)" }
        if let pw = getpwuid(uid) { return String(cString: pw.pointee.pw_name) }
        return "uid \(uid)"
    }
}

enum ProcessEngine {
    static func list() -> [ProcEntry] {
        let r = Shell.run("/bin/ps", ["-axo", "pid=,pcpu=,rss=,uid=,comm="], timeout: 10)
        var out: [ProcEntry] = []
        for line in r.output.split(separator: "\n") {
            let cols = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard cols.count == 5, let pid = Int32(cols[0]),
                  let cpu = Double(cols[1].replacingOccurrences(of: ",", with: ".")),
                  let rss = Int64(cols[2]), let uid = UInt32(cols[3]) else { continue }
            out.append(ProcEntry(pid: pid, cpu: cpu, memBytes: rss * 1024, uid: uid,
                                 path: String(cols[4]).trimmingCharacters(in: .whitespaces)))
        }
        return out
    }

    /// Ruta del primer paquete .app que contiene el ejecutable.
    static func outerApp(_ path: String) -> URL? {
        guard let r = path.range(of: ".app/") else { return nil }
        return URL(fileURLWithPath: String(path[..<r.lowerBound]) + ".app")
    }

    static func group(_ entries: [ProcEntry]) -> [ProcessGroup] {
        var dict: [String: ProcessGroup] = [:]
        for e in entries {
            let app = outerApp(e.path)
            let key = (app?.path ?? e.path) + "|\(e.uid)"
            let name = app.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
                ?? URL(fileURLWithPath: e.path).lastPathComponent
            if var g = dict[key] {
                g.pids.append(e.pid)
                g.cpu += e.cpu
                g.memBytes += e.memBytes
                dict[key] = g
            } else {
                dict[key] = ProcessGroup(id: key, name: name, appURL: app, path: app?.path ?? e.path, pids: [e.pid],
                                         cpu: e.cpu, memBytes: e.memBytes, uid: e.uid)
            }
        }
        return Array(dict.values)
    }
}

@MainActor
final class ProcessesModel: ObservableObject {
    enum SortOrder: String, CaseIterable, Identifiable {
        case memory = "Memoria", cpu = "CPU", name = "Nombre"
        var id: String { rawValue }
    }

    @Published var groups: [ProcessGroup] = []
    @Published var sort: SortOrder = .memory
    @Published var search = ""
    @Published var onlyMine = true
    @Published var message: String?
    private var refreshing = false

    var visible: [ProcessGroup] {
        let q = search.trimmingCharacters(in: .whitespaces)
        var list = groups.filter { (!onlyMine || $0.isOwn) && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)) }
        switch sort {
        case .memory: list.sort { $0.memBytes > $1.memBytes }
        case .cpu: list.sort { $0.cpu > $1.cpu }
        case .name: list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return list
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        let result = await Task.detached(priority: .utility) { ProcessEngine.group(ProcessEngine.list()) }.value
        groups = result
        refreshing = false
    }

    /// Cierra la app de forma ordenada (como ⌘Q). force = forzar salida.
    func quit(_ g: ProcessGroup, force: Bool) {
        guard g.canQuit else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        let pids = g.pids.filter { $0 != me && $0 > 1 }
        var handled = false
        if let app = g.appURL {
            let running = NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.standardizedFileURL == app.standardizedFileURL }
            for r in running {
                handled = force ? r.forceTerminate() : r.terminate()
            }
        }
        var denied = 0
        if !handled || force {
            for pid in pids where kill(pid, force ? SIGKILL : SIGTERM) != 0 {
                if errno == EPERM { denied += 1 }
            }
        }
        message = denied > 0
            ? "«\(g.name)» pertenece al sistema u otro usuario: macOS no permite cerrarlo desde aquí."
            : (force ? "Se forzó el cierre de «\(g.name)»." : "Se pidió a «\(g.name)» que se cierre.")
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await refresh()
        }
    }
}
