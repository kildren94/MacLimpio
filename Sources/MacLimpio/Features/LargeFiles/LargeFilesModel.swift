import Foundation
import AppKit

struct LargeFile: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let size: Int64
    let lastUsed: Date?
    let kind: String
    let isPackage: Bool
}

enum LargeFilesEngine {
    /// Tamaño mínimo que se recolecta; los filtros de la vista trabajan sobre esta lista.
    static let collectMin: Int64 = 50 * 1024 * 1024

    static func scan(root: URL, avoidContainers: Bool, progress: @escaping (Int) -> Void) -> [LargeFile] {
        let skip = Set([FS.url("~/.Trash").path] + (avoidContainers ? Permissions.containerFolders : []))
        let keys: [URLResourceKey] = [.isRegularFileKey, .isPackageKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey,
                                      .fileAllocatedSizeKey, .contentAccessDateKey, .contentModificationDateKey,
                                      .localizedTypeDescriptionKey]
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                      options: [.skipsPackageDescendants],
                                                      errorHandler: { _, _ in true }) else { return [] }
        var out: [LargeFile] = []
        var count = 0
        for case let url as URL in en {
            if Task.isCancelled { break }
            count += 1
            if count % 3000 == 0 { progress(count) }
            if skip.contains(url.path) { en.skipDescendants(); continue }
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { continue }
            let isPackage = v.isPackage == true
            guard v.isRegularFile == true || isPackage else { continue }
            let size = isPackage ? FS.size(of: url) : Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            guard size >= collectMin else { continue }
            let used = [v.contentAccessDate, v.contentModificationDate].compactMap { $0 }.max()
            out.append(LargeFile(url: url, size: size, lastUsed: used,
                                 kind: v.localizedTypeDescription ?? url.pathExtension.uppercased(),
                                 isPackage: isPackage))
        }
        return out.sorted { $0.size > $1.size }
    }
}

@MainActor
final class LargeFilesModel: ObservableObject {
    enum SortOrder: String, CaseIterable, Identifiable {
        case size = "Tamaño", oldest = "Más antiguos primero", name = "Nombre"
        var id: String { rawValue }
    }

    static let sizeOptions: [(label: String, bytes: Int64)] = [
        ("50 MB", 50 << 20), ("100 MB", 100 << 20), ("250 MB", 250 << 20),
        ("500 MB", 500 << 20), ("1 GB", 1 << 30), ("5 GB", 5 << 30)
    ]
    static let ageOptions: [(label: String, days: Int)] = [
        ("Cualquier fecha", 0), ("Sin usar hace 1 mes", 30), ("Sin usar hace 3 meses", 90),
        ("Sin usar hace 6 meses", 180), ("Sin usar hace 1 año", 365)
    ]

    @Published var all: [LargeFile] = []
    @Published var selected: Set<URL> = []
    @Published var isScanning = false
    @Published var hasScanned = false
    @Published var scanned = 0
    @Published var root: URL = FS.home
    @Published var minSizeIndex = 1
    @Published var ageIndex = 0
    @Published var sort: SortOrder = .size
    @Published var message: String?

    private var scanTask: Task<[LargeFile], Never>?

    var visible: [LargeFile] {
        let minSize = Self.sizeOptions[minSizeIndex].bytes
        let days = Self.ageOptions[ageIndex].days
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        var list = all.filter { f in
            f.size >= minSize && (days == 0 || (f.lastUsed ?? .distantPast) < cutoff)
        }
        switch sort {
        case .size: break
        case .oldest: list.sort { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        case .name: list.sort { $0.url.lastPathComponent.localizedCaseInsensitiveCompare($1.url.lastPathComponent) == .orderedAscending }
        }
        return list
    }

    var visibleSize: Int64 { visible.reduce(0) { $0 + $1.size } }
    var selectedSize: Int64 { all.filter { selected.contains($0.url) }.reduce(0) { $0 + $1.size } }

    func chooseRoot() {
        if let url = chooseFolder(title: "Elige dónde buscar archivos grandes") {
            root = url
            scan()
        }
    }

    func scan() {
        scanTask?.cancel()
        isScanning = true
        scanned = 0
        message = nil
        let url = root
        let avoid = Permissions.avoidAppContainers
        let task = Task.detached(priority: .userInitiated) { () -> [LargeFile] in
            LargeFilesEngine.scan(root: url, avoidContainers: avoid) { n in
                Task { @MainActor [weak self] in self?.scanned = n }
            }
        }
        scanTask = task
        Task {
            let result = await task.value
            guard self.scanTask == task else { return }
            self.all = result
            self.selected = []
            self.isScanning = false
            self.hasScanned = true
        }
    }

    func cancel() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    func toggle(_ f: LargeFile) {
        if selected.contains(f.url) { selected.remove(f.url) } else { selected.insert(f.url) }
    }

    func trashSelected() {
        let urls = Array(selected)
        let size = selectedSize
        FS.recycle(urls) { [weak self] trashed, error in
            guard let self = self else { return }
            let gone = Set(trashed.map { $0.standardizedFileURL })
            self.all.removeAll { gone.contains($0.url.standardizedFileURL) }
            self.selected.subtract(trashed)
            self.selected = self.selected.filter { u in self.all.contains { $0.url == u } }
            if trashed.count == urls.count {
                self.message = "Se movieron \(trashed.count) archivo(s) (\(Fmt.bytes(size))) a la Papelera. Vacíala para liberar el espacio."
            } else {
                self.message = "Se movieron \(trashed.count) de \(urls.count) archivos." + (error.map { " \($0.localizedDescription)" } ?? "")
            }
        }
    }
}
