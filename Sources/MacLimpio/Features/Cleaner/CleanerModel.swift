import Foundation
import SwiftUI

struct CleanCategory: Identifiable {
    let id: String
    let name: String
    let detail: String
    let icon: String
    /// Carpetas cuyo *contenido* se elimina (la carpeta en sí se conserva).
    let roots: [String]
    /// Solo elementos sin modificar hace al menos N días (0 = todos).
    var minAgeDays: Int = 0
    /// Si se indica, solo archivos con estas extensiones.
    var extensions: [String]? = nil
    /// Seleccionada por defecto tras analizar.
    var defaultOn: Bool = true
    /// Siempre se borra definitivamente (p. ej. la Papelera).
    var alwaysDelete: Bool = false
}

struct CleanEntry: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let size: Int64
}

struct CategoryResult: Identifiable {
    let category: CleanCategory
    var entries: [CleanEntry]
    var inaccessible: Bool
    var id: String { category.id }
    var total: Int64 { entries.reduce(0) { $0 + $1.size } }
}

enum CleanerEngine {
    static let categories: [CleanCategory] = [
        CleanCategory(id: "caches", name: "Cachés de aplicaciones",
                      detail: "Datos temporales que las apps vuelven a generar. Cierra las apps antes de limpiar.",
                      icon: "internaldrive", roots: ["~/Library/Caches"]),
        CleanCategory(id: "logs", name: "Registros (logs)",
                      detail: "Historiales de diagnóstico de apps y del usuario.",
                      icon: "doc.text", roots: ["~/Library/Logs"]),
        CleanCategory(id: "tmp", name: "Archivos temporales",
                      detail: "Temporales de tu usuario con más de 3 días sin usarse.",
                      icon: "clock", roots: [NSTemporaryDirectory()], minAgeDays: 3),
        CleanCategory(id: "xcode", name: "Datos de compilación de Xcode",
                      detail: "DerivedData y cachés del simulador. Se regeneran al compilar.",
                      icon: "hammer",
                      roots: ["~/Library/Developer/Xcode/DerivedData", "~/Library/Developer/CoreSimulator/Caches"]),
        CleanCategory(id: "devicesupport", name: "Soporte de dispositivos de Xcode",
                      detail: "Símbolos de depuración de iPhone/iPad conectados alguna vez a Xcode. Se vuelven a descargar al conectar el equipo.",
                      icon: "iphone", roots: ["~/Library/Developer/Xcode/iOS DeviceSupport",
                                              "~/Library/Developer/Xcode/watchOS DeviceSupport"]),
        CleanCategory(id: "mail", name: "Adjuntos descargados de Mail",
                      detail: "Copias de adjuntos que abriste desde Mail. Los originales siguen en el correo.",
                      icon: "paperclip",
                      roots: ["~/Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
                              "~/Library/Mail Downloads"]),
        CleanCategory(id: "ipsw", name: "Instaladores de iOS / iPadOS",
                      detail: "Archivos .ipsw que el Finder descargó para actualizar o restaurar un iPhone o iPad.",
                      icon: "ipad", roots: ["~/Library/iTunes/iPhone Software Updates",
                                            "~/Library/iTunes/iPad Software Updates",
                                            "~/Library/iTunes/iPod Software Updates"]),
        CleanCategory(id: "dev", name: "Cachés de desarrollo",
                      detail: "npm y Gradle. Se descargan de nuevo cuando hagan falta.",
                      icon: "shippingbox", roots: ["~/.npm/_cacache", "~/.gradle/caches"], defaultOn: false),
        CleanCategory(id: "partial", name: "Descargas incompletas",
                      detail: "Descargas a medias de Chrome, Safari y Firefox de hace más de un día (las que están en curso no se tocan).",
                      icon: "arrow.down.circle", roots: ["~/Downloads"], minAgeDays: 1,
                      extensions: ["crdownload", "part", "download", "partial"]),
        CleanCategory(id: "trash", name: "Papelera",
                      detail: "Elementos que ya están en la Papelera. Se borran definitivamente.",
                      icon: "trash", roots: ["~/.Trash"], defaultOn: false, alwaysDelete: true)
    ]

    static func scan(_ cat: CleanCategory) -> CategoryResult {
        var entries: [CleanEntry] = []
        var inaccessible = false
        let cutoff = Date().addingTimeInterval(-Double(cat.minAgeDays) * 86_400)
        for root in cat.roots {
            let rootURL = FS.url(root)
            if Permissions.avoidAppContainers && Permissions.isInsideAppContainer(rootURL) {
                inaccessible = true
                continue
            }
            guard FS.exists(rootURL) else { continue }
            guard let children = FS.children(of: rootURL) else { inaccessible = true; continue }
            for child in children {
                if child.lastPathComponent == ".DS_Store" || child.lastPathComponent == ".localized" { continue }
                if let exts = cat.extensions, !exts.contains(child.pathExtension.lowercased()) { continue }
                if cat.id == "tmp" && child.lastPathComponent.hasPrefix("com.apple.") { continue }
                if cat.minAgeDays > 0, newestModification(child, since: cutoff) { continue }
                let size = FS.size(of: child)
                if size > 0 || cat.extensions != nil || cat.alwaysDelete {
                    entries.append(CleanEntry(url: child, size: size))
                }
            }
        }
        entries.sort { $0.size > $1.size }
        return CategoryResult(category: cat, entries: entries, inaccessible: inaccessible)
    }

    /// ¿El elemento (o algo dentro de él) se modificó después de `cutoff`?
    /// Una carpeta antigua puede contener archivos que un programa sigue usando.
    private static func newestModification(_ url: URL, since cutoff: Date) -> Bool {
        if let d = FS.modificationDate(url), d > cutoff { return true }
        guard FS.isDirectory(url),
              let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.contentModificationDateKey],
                                                      options: [], errorHandler: { _, _ in true }) else { return false }
        var checked = 0
        for case let f as URL in en {
            checked += 1
            if checked > 5_000 { return true }   // carpeta enorme: mejor no tocarla
            if let d = FS.modificationDate(f), d > cutoff { return true }
        }
        return false
    }
}

@MainActor
final class CleanerModel: ObservableObject {
    @Published var results: [CategoryResult] = []
    @Published var selected: Set<URL> = []
    @Published var isScanning = false
    @Published var isCleaning = false
    @Published var progressText = ""
    @Published var moveToTrash = true
    @Published var lastMessage: String?
    @Published var hasScanned = false

    var totalFound: Int64 { results.reduce(0) { $0 + $1.total } }

    var selectedEntries: [(CleanEntry, CleanCategory)] {
        results.flatMap { r in r.entries.filter { selected.contains($0.url) }.map { ($0, r.category) } }
    }

    var selectedSize: Int64 { selectedEntries.reduce(0) { $0 + $1.0.size } }

    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        lastMessage = nil
        var out: [CategoryResult] = []
        for cat in CleanerEngine.categories {
            progressText = "Analizando \(cat.name.lowercased())…"
            let r = await Task.detached(priority: .userInitiated) { CleanerEngine.scan(cat) }.value
            if !r.entries.isEmpty || r.inaccessible { out.append(r) }
        }
        results = out
        selected = Set(out.filter { $0.category.defaultOn }.flatMap { $0.entries.map(\.url) })
        isScanning = false
        hasScanned = true
        progressText = ""
    }

    func isCategoryOn(_ r: CategoryResult) -> Bool {
        !r.entries.isEmpty && r.entries.allSatisfy { selected.contains($0.url) }
    }

    func setCategory(_ r: CategoryResult, on: Bool) {
        for e in r.entries {
            if on { selected.insert(e.url) } else { selected.remove(e.url) }
        }
    }

    func toggle(_ e: CleanEntry) {
        if selected.contains(e.url) { selected.remove(e.url) } else { selected.insert(e.url) }
    }

    func clean() async {
        let items = selectedEntries
        guard !items.isEmpty else { return }
        isCleaning = true
        progressText = "Limpiando…"
        let useTrash = moveToTrash
        let (done, failed) = await Task.detached(priority: .userInitiated) { () -> (Int64, [String]) in
            var freed: Int64 = 0
            var errors: [String] = []
            let fm = FileManager.default
            for (entry, cat) in items {
                do {
                    if useTrash && !cat.alwaysDelete {
                        try fm.trashItem(at: entry.url, resultingItemURL: nil)
                    } else {
                        try fm.removeItem(at: entry.url)
                    }
                    freed += entry.size
                } catch {
                    errors.append(entry.url.lastPathComponent)
                }
            }
            return (freed, errors)
        }.value
        isCleaning = false
        var msg = useTrash
            ? "Se movieron \(Fmt.bytes(done)) a la Papelera. Vacíala para recuperar el espacio."
            : "Se liberaron \(Fmt.bytes(done))."
        if !failed.isEmpty {
            msg += " \(failed.count) elemento(s) no se pudieron borrar (en uso o protegidos por macOS)."
        }
        await scan()
        lastMessage = msg
    }
}
