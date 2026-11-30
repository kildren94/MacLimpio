import Foundation
import AppKit

struct DeviceBackup: Identifiable {
    var id: URL { url }
    let url: URL
    let deviceName: String
    let model: String?
    let osVersion: String?
    let date: Date?
    let size: Int64
    let encrypted: Bool
}

struct LocalSnapshot: Identifiable, Hashable {
    var id: String { name }
    let name: String
    /// Parte de fecha que entiende «tmutil deletelocalsnapshots», p. ej. 2026-11-30-101500
    let stamp: String
    let date: Date?
}

enum BackupsEngine {
    static var backupFolder: URL { FS.url("~/Library/Application Support/MobileSync/Backup") }

    static func deviceBackups() -> (items: [DeviceBackup], accessible: Bool) {
        let folder = backupFolder
        guard FS.exists(folder) else { return ([], true) }
        guard let dirs = FS.children(of: folder) else { return ([], false) }
        var out: [DeviceBackup] = []
        for d in dirs where FS.isDirectory(d) {
            let info = NSDictionary(contentsOf: d.appendingPathComponent("Info.plist"))
            let manifest = NSDictionary(contentsOf: d.appendingPathComponent("Manifest.plist"))
            let name = (info?["Device Name"] as? String) ?? (info?["Display Name"] as? String) ?? "Dispositivo desconocido"
            out.append(DeviceBackup(url: d,
                                    deviceName: name,
                                    model: info?["Product Name"] as? String ?? info?["Product Type"] as? String,
                                    osVersion: info?["Product Version"] as? String,
                                    date: (info?["Last Backup Date"] as? Date) ?? FS.modificationDate(d),
                                    size: FS.size(of: d),
                                    encrypted: (manifest?["IsEncrypted"] as? Bool) ?? false))
        }
        return (out.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }, true)
    }

    static func snapshots() -> [LocalSnapshot] {
        let r = Shell.run("/usr/bin/tmutil", ["listlocalsnapshots", "/"], timeout: 30)
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd-HHmmss"
        var out: [LocalSnapshot] = []
        for raw in r.output.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let range = line.range(of: "com.apple.TimeMachine.") else { continue }
            var stamp = String(line[range.upperBound...])
            if stamp.hasSuffix(".local") { stamp = String(stamp.dropLast(6)) }
            out.append(LocalSnapshot(name: line, stamp: stamp, date: parser.date(from: stamp)))
        }
        return out.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// Espacio "purgable": lo que macOS puede liberar por su cuenta (snapshots, cachés de iCloud, etc.).
    static func purgeable() -> Int64 {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let important = v?.volumeAvailableCapacityForImportantUsage ?? 0
        let plain = Int64(v?.volumeAvailableCapacity ?? 0)
        return max(0, important - plain)
    }
}

@MainActor
final class BackupsModel: ObservableObject {
    @Published var backups: [DeviceBackup] = []
    @Published var backupsAccessible = true
    @Published var snapshots: [LocalSnapshot] = []
    @Published var selectedSnapshots: Set<String> = []
    @Published var purgeable: Int64 = 0
    @Published var isLoading = false
    @Published var loaded = false
    @Published var isDeletingSnapshots = false
    @Published var message: String?

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        let (b, snaps, purge) = await Task.detached(priority: .userInitiated) { () -> ((items: [DeviceBackup], accessible: Bool), [LocalSnapshot], Int64) in
            (BackupsEngine.deviceBackups(), BackupsEngine.snapshots(), BackupsEngine.purgeable())
        }.value
        backups = b.items
        backupsAccessible = b.accessible
        snapshots = snaps
        selectedSnapshots = selectedSnapshots.intersection(Set(snaps.map(\.id)))
        purgeable = purge
        isLoading = false
        loaded = true
    }

    func trash(_ backup: DeviceBackup) {
        FS.recycle([backup.url]) { [weak self] trashed, error in
            guard let self = self else { return }
            if trashed.isEmpty {
                self.message = "No se pudo mover el respaldo" + (error.map { ": \($0.localizedDescription)" } ?? ".") +
                    " Comprueba que MacLimpio tenga «Acceso total al disco»."
            } else {
                self.backups.removeAll { $0.url == backup.url }
                self.message = "El respaldo de «\(backup.deviceName)» (\(Fmt.bytes(backup.size))) se movió a la Papelera."
            }
        }
    }

    func toggle(_ s: LocalSnapshot) {
        if selectedSnapshots.contains(s.id) { selectedSnapshots.remove(s.id) } else { selectedSnapshots.insert(s.id) }
    }

    func deleteSelectedSnapshots() async {
        // Solo fechas con dígitos y guiones: el texto va a un comando con privilegios de administrador.
        let stamps = snapshots.filter { selectedSnapshots.contains($0.id) }.map(\.stamp)
            .filter { !$0.isEmpty && $0.allSatisfy { $0.isNumber || $0 == "-" } }
        guard !stamps.isEmpty else { return }
        isDeletingSnapshots = true
        let command = stamps.map { "/usr/bin/tmutil deletelocalsnapshots \($0)" }.joined(separator: "; ")
        let r = await Task.detached(priority: .userInitiated) { Admin.run(command) }.value
        isDeletingSnapshots = false
        if Admin.wasCancelled(r) {
            message = "Operación cancelada."
        } else if r.status == 0 {
            message = "Se eliminaron \(stamps.count) snapshot(s). macOS puede tardar unos minutos en mostrar el espacio liberado."
        } else {
            message = "No se pudieron eliminar: \(r.output.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
        selectedSnapshots = []
        await load()
    }
}
