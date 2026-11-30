import Foundation
import AppKit

/// Nodo del árbol de uso de disco.
final class DiskNode: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let isDirectory: Bool
    /// Agrupa elementos pequeños ("Otros archivos"); no es una ruta real.
    let isAggregate: Bool
    var size: Int64 = 0
    var children: [DiskNode] = []
    weak var parent: DiskNode?

    init(url: URL, name: String, isDirectory: Bool, isAggregate: Bool = false) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isAggregate = isAggregate
    }

    var canOpen: Bool { isDirectory && !isAggregate && !children.isEmpty }

    var path: [DiskNode] {
        var chain: [DiskNode] = [self]
        var p = parent
        while let n = p { chain.insert(n, at: 0); p = n.parent }
        return chain
    }
}

enum DiskScanner {
    /// Al analizar "/", se omiten volúmenes y enlaces que contarían el mismo espacio dos veces.
    static let skipPaths: Set<String> = ["/System/Volumes", "/Volumes", "/dev", "/net", "/home", "/cores", "/private/var/vm"]
    /// Archivos y carpetas por debajo de este tamaño se agrupan en "Otros".
    static let minNodeSize: Int64 = 2 * 1024 * 1024

    static func scan(root: URL, avoidContainers: Bool, progress: @escaping (Int, String) -> Void) -> DiskNode? {
        let skip = skipPaths.union(avoidContainers ? Set(Permissions.containerFolders) : [])
        let name = root.path == "/" ? "Disco de arranque" : FileManager.default.displayName(atPath: root.path)
        let node = DiskNode(url: root, name: name, isDirectory: true)
        var count = 0
        build(node, skip: skip, count: &count, progress: progress)
        return Task.isCancelled ? nil : node
    }

    private static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]

    private static func build(_ node: DiskNode, skip: Set<String>, count: inout Int, progress: (Int, String) -> Void) {
        if Task.isCancelled { return }
        guard let items = try? FileManager.default.contentsOfDirectory(at: node.url, includingPropertiesForKeys: keys, options: []) else { return }
        var otherSize: Int64 = 0
        var otherCount = 0
        for item in items {
            guard let v = try? item.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { continue }
            if v.isDirectory == true {
                if skip.contains(item.path) { continue }
                let child = DiskNode(url: item, name: item.lastPathComponent, isDirectory: true)
                child.parent = node
                build(child, skip: skip, count: &count, progress: progress)
                node.size += child.size
                if child.size >= minNodeSize {
                    node.children.append(child)
                } else if child.size > 0 {
                    otherSize += child.size
                    otherCount += 1
                }
            } else {
                count += 1
                if count % 2500 == 0 { progress(count, node.url.path) }
                let s = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                node.size += s
                if s >= minNodeSize {
                    let f = DiskNode(url: item, name: item.lastPathComponent, isDirectory: false)
                    f.size = s
                    f.parent = node
                    node.children.append(f)
                } else {
                    otherSize += s
                    otherCount += 1
                }
            }
        }
        if otherSize > 0 {
            let o = DiskNode(url: node.url, name: "\(otherCount) elementos pequeños", isDirectory: false, isAggregate: true)
            o.size = otherSize
            o.parent = node
            node.children.append(o)
        }
        node.children.sort { $0.size > $1.size }
    }
}

/// Un trozo del gráfico de anillos. start/end van de 0 a 1 (fracción de la vuelta).
struct RingSegment: Identifiable {
    let node: DiskNode
    let depth: Int
    let start: Double
    let end: Double
    let colorIndex: Int
    var id: UUID { node.id }
}

@MainActor
final class DiskMapModel: ObservableObject {
    enum Scope: String, CaseIterable, Identifiable {
        case home = "Carpeta personal"
        case disk = "Disco completo"
        case custom = "Otra carpeta…"
        var id: String { rawValue }
    }

    @Published var root: DiskNode?
    @Published var current: DiskNode?
    @Published var hovered: DiskNode?
    @Published var selected: DiskNode?
    @Published var isScanning = false
    @Published var scannedFiles = 0
    @Published var currentPath = ""
    @Published var message: String?
    @Published var scope: Scope = .home

    static let maxDepth = 4
    private var scanTask: Task<DiskNode?, Never>?

    func start(_ scope: Scope) {
        self.scope = scope
        switch scope {
        case .home: scan(FS.home)
        case .disk: scan(URL(fileURLWithPath: "/"))
        case .custom:
            if let url = chooseFolder(title: "Elige la carpeta que quieres analizar") { scan(url) }
        }
    }

    func scan(_ url: URL) {
        scanTask?.cancel()
        isScanning = true
        scannedFiles = 0
        currentPath = ""
        message = nil
        root = nil
        current = nil
        hovered = nil
        selected = nil
        let avoid = Permissions.avoidAppContainers
        let task = Task.detached(priority: .userInitiated) { () -> DiskNode? in
            DiskScanner.scan(root: url, avoidContainers: avoid) { n, path in
                Task { @MainActor [weak self] in
                    self?.scannedFiles = n
                    self?.currentPath = path
                }
            }
        }
        scanTask = task
        Task {
            let node = await task.value
            guard self.scanTask == task else { return }
            self.isScanning = false
            self.root = node
            self.current = node
        }
    }

    func cancel() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    func open(_ node: DiskNode) {
        if node.canOpen {
            current = node
            hovered = nil
            selected = nil
        } else {
            selected = node
        }
    }

    func goUp() {
        if let p = current?.parent { current = p; hovered = nil; selected = nil }
    }

    func canTrash(_ node: DiskNode) -> Bool {
        !node.isAggregate && node.parent != nil && !FS.isProtectedLocation(node.url)
    }

    func trash(_ node: DiskNode) {
        guard canTrash(node), let parent = node.parent else {
            message = "«\(node.name)» es una carpeta del sistema o de tu usuario: MacLimpio no la borra."
            return
        }
        FS.recycle([node.url]) { [weak self] trashed, error in
            guard let self = self else { return }
            if trashed.isEmpty {
                self.message = "No se pudo mover «\(node.name)» a la Papelera" + (error.map { ": \($0.localizedDescription)" } ?? ".")
                return
            }
            self.objectWillChange.send()
            parent.children.removeAll { $0 === node }
            var p: DiskNode? = parent
            while let n = p { n.size -= node.size; p = n.parent }
            if self.selected === node { self.selected = nil }
            if self.hovered === node { self.hovered = nil }
            self.message = "«\(node.name)» (\(Fmt.bytes(node.size))) se movió a la Papelera."
        }
    }

    /// Calcula los anillos a dibujar a partir del nodo actual.
    func segments() -> [RingSegment] {
        guard let center = current, center.size > 0 else { return [] }
        var out: [RingSegment] = []
        func walk(_ node: DiskNode, depth: Int, start: Double, span: Double, color: Int?) {
            guard depth <= Self.maxDepth, node.size > 0 else { return }
            var angle = start
            for (i, child) in node.children.enumerated() {
                let s = span * Double(child.size) / Double(node.size)
                defer { angle += s }
                if s < 0.0025 { continue }
                let c = color ?? i
                out.append(RingSegment(node: child, depth: depth, start: angle, end: angle + s, colorIndex: c))
                if child.isDirectory && !child.isAggregate {
                    walk(child, depth: depth + 1, start: angle, span: s, color: c)
                }
            }
        }
        walk(center, depth: 1, start: 0, span: 1, color: nil)
        return out
    }
}
