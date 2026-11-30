import Foundation
import AppKit
import CryptoKit

struct DupFile: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let created: Date?
}

struct DuplicateGroup: Identifiable {
    let id = UUID()
    let size: Int64
    var files: [DupFile]
    var wasted: Int64 { size * Int64(max(0, files.count - 1)) }
}

enum DuplicatesEngine {
    /// Carpetas que nunca se revisan: dependencias de proyectos y control de versiones.
    static let skipNames: Set<String> = ["node_modules", ".git", ".svn", "Pods", "DerivedData", ".Trash", "venv", ".venv"]

    static func scan(root: URL, minSize: Int64, includeLibrary: Bool,
                     progress: @escaping (String, Double) -> Void) -> [DuplicateGroup] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .totalFileAllocatedSizeKey,
                                      .fileAllocatedSizeKey, .creationDateKey, .fileResourceIdentifierKey]
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                      options: [.skipsPackageDescendants],
                                                      errorHandler: { _, _ in true }) else { return [] }
        let library = FS.url("~/Library").path

        // 1. Agrupar por tamaño exacto
        var bySize: [Int64: [DupFile]] = [:]
        var seenIDs = Set<String>()
        var count = 0
        for case let url as URL in en {
            if Task.isCancelled { return [] }
            let name = url.lastPathComponent
            if skipNames.contains(name) || (name.hasPrefix(".") && name != ".") {
                en.skipDescendants()
                continue
            }
            if !includeLibrary && url.path == library { en.skipDescendants(); continue }
            guard let v = try? url.resourceValues(forKeys: Set(keys)),
                  v.isRegularFile == true, v.isSymbolicLink != true,
                  let size = v.fileSize, Int64(size) >= minSize else { continue }
            // Solo en iCloud/Dropbox/OneDrive: leerlo lo descargaría y no ocupa espacio local.
            if (v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0) == 0 { continue }
            // Enlaces duros apuntan al mismo archivo: no son duplicados reales.
            if let rid = v.fileResourceIdentifier {
                let key = "\(rid)"
                if seenIDs.contains(key) { continue }
                seenIDs.insert(key)
            }
            bySize[Int64(size), default: []].append(DupFile(url: url, created: v.creationDate))
            count += 1
            if count % 2000 == 0 { progress("Revisando archivos… \(count)", 0.05) }
        }

        let sizeGroups = bySize.filter { $0.value.count > 1 }
        let total = sizeGroups.count
        var groups: [DuplicateGroup] = []
        var done = 0

        // 2. Comparar primero un fragmento y luego el archivo completo
        for (size, files) in sizeGroups {
            if Task.isCancelled { return [] }
            done += 1
            if done % 20 == 0 || done == total {
                progress("Comparando contenido… \(done) de \(total) grupos", 0.1 + 0.9 * Double(done) / Double(max(total, 1)))
            }
            var byHead: [String: [DupFile]] = [:]
            for f in files {
                if let h = headHash(f.url) { byHead[h, default: []].append(f) }
            }
            for (_, candidates) in byHead where candidates.count > 1 {
                var byFull: [String: [DupFile]] = [:]
                for f in candidates {
                    if let h = size <= 64 * 1024 ? headHash(f.url) : FS.sha256(f.url) {
                        byFull[h, default: []].append(f)
                    }
                }
                for (_, same) in byFull where same.count > 1 {
                    // El más antiguo primero: es el que se sugiere conservar.
                    let sorted = same.sorted { ($0.created ?? .distantFuture) < ($1.created ?? .distantFuture) }
                    groups.append(DuplicateGroup(size: size, files: sorted))
                }
            }
        }
        return groups.sorted { $0.wasted > $1.wasted }
    }

    /// Hash de los primeros 64 KB (descarta rápido los archivos distintos).
    private static func headHash(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        guard let data = FS.read(h, upTo: 64 * 1024) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
final class DuplicatesModel: ObservableObject {
    static let sizeOptions: [(label: String, bytes: Int64)] = [
        ("100 KB", 100 << 10), ("1 MB", 1 << 20), ("10 MB", 10 << 20), ("100 MB", 100 << 20)
    ]

    @Published var groups: [DuplicateGroup] = []
    @Published var selected: Set<URL> = []
    @Published var isScanning = false
    @Published var hasScanned = false
    @Published var progressText = ""
    @Published var progress: Double = 0
    @Published var root: URL = FS.home
    @Published var minSizeIndex = 1
    @Published var includeLibrary = false
    @Published var message: String?

    private var scanTask: Task<[DuplicateGroup], Never>?

    var totalWasted: Int64 { groups.reduce(0) { $0 + $1.wasted } }

    var selectedSize: Int64 {
        groups.reduce(0) { acc, g in acc + g.size * Int64(g.files.filter { selected.contains($0.url) }.count) }
    }

    func chooseRoot() {
        if let url = chooseFolder(title: "Elige dónde buscar duplicados") {
            root = url
            scan()
        }
    }

    func scan() {
        scanTask?.cancel()
        isScanning = true
        progress = 0
        progressText = "Revisando archivos…"
        message = nil
        let url = root
        let minSize = Self.sizeOptions[minSizeIndex].bytes
        let lib = includeLibrary
        let task = Task.detached(priority: .userInitiated) { () -> [DuplicateGroup] in
            DuplicatesEngine.scan(root: url, minSize: minSize, includeLibrary: lib) { text, p in
                Task { @MainActor [weak self] in
                    self?.progressText = text
                    self?.progress = p
                }
            }
        }
        scanTask = task
        Task {
            let result = await task.value
            guard self.scanTask == task else { return }
            self.groups = result
            self.selectAllButOldest()
            self.isScanning = false
            self.hasScanned = true
        }
    }

    func cancel() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    /// Marca todas las copias menos la más antigua de cada grupo.
    func selectAllButOldest() {
        selected = Set(groups.flatMap { $0.files.dropFirst().map(\.url) })
    }

    func clearSelection() { selected = [] }

    /// Nunca deja seleccionadas todas las copias de un grupo.
    func toggle(_ f: DupFile, in group: DuplicateGroup) {
        if selected.contains(f.url) {
            selected.remove(f.url)
        } else {
            let othersSelected = group.files.filter { $0.url != f.url }.allSatisfy { selected.contains($0.url) }
            if othersSelected {
                NSSound.beep()
                message = "Debes conservar al menos una copia de cada archivo."
                return
            }
            selected.insert(f.url)
        }
    }

    func trashSelected() {
        // Seguridad extra: si un grupo quedara sin copias, se conserva la primera.
        var urls: [URL] = []
        for g in groups {
            let chosen = g.files.filter { selected.contains($0.url) }
            urls += (chosen.count == g.files.count ? Array(chosen.dropFirst()) : chosen).map(\.url)
        }
        let size = selectedSize
        FS.recycle(urls) { [weak self] trashed, error in
            guard let self = self else { return }
            let gone = Set(trashed.map { $0.standardizedFileURL })
            self.groups = self.groups.compactMap { g in
                var g = g
                g.files.removeAll { gone.contains($0.url.standardizedFileURL) }
                return g.files.count > 1 ? g : nil
            }
            self.selected = self.selected.filter { u in !gone.contains(u.standardizedFileURL) }
            self.message = trashed.count == urls.count
                ? "Se movieron \(trashed.count) copias (\(Fmt.bytes(size))) a la Papelera."
                : "Se movieron \(trashed.count) de \(urls.count) copias." + (error.map { " \($0.localizedDescription)" } ?? "")
        }
    }
}
