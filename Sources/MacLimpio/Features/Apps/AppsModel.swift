import Foundation
import AppKit

struct RelatedFile: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let location: String
    let size: Int64
    let system: Bool
}

enum AppsEngine {
    /// (ruta, etiqueta, ¿buscar también por nombre de la app?, ¿carpeta del sistema?)
    static let locations: [(path: String, label: String, byName: Bool, system: Bool)] = [
        ("~/Library/Application Support", "Application Support", true, false),
        ("~/Library/Caches", "Cachés", true, false),
        ("~/Library/Preferences", "Preferencias", false, false),
        ("~/Library/Preferences/ByHost", "Preferencias (ByHost)", false, false),
        ("~/Library/Containers", "Contenedor", false, false),
        ("~/Library/Group Containers", "Contenedor de grupo", false, false),
        ("~/Library/Application Scripts", "Scripts", false, false),
        ("~/Library/Saved Application State", "Estado guardado", false, false),
        ("~/Library/HTTPStorages", "HTTPStorages", false, false),
        ("~/Library/WebKit", "WebKit", false, false),
        ("~/Library/Cookies", "Cookies", false, false),
        ("~/Library/Logs", "Registros", true, false),
        ("~/Library/LaunchAgents", "Inicio automático", false, false),
        ("/Library/Application Support", "Application Support (sistema)", true, true),
        ("/Library/Caches", "Cachés (sistema)", false, true),
        ("/Library/Preferences", "Preferencias (sistema)", false, true),
        ("/Library/LaunchAgents", "Inicio automático (sistema)", false, true),
        ("/Library/LaunchDaemons", "Servicio en segundo plano", false, true),
        ("/Library/PrivilegedHelperTools", "Ayudante con privilegios", false, true)
    ]

    static func relatedFiles(for app: InstalledApp, otherIDs: Set<String>, avoidContainers: Bool) -> [RelatedFile] {
        let id = app.bundleID?.lowercased()
        // Otras apps cuyo identificador empieza igual (p. ej. com.google.chrome.canary al desinstalar Chrome)
        let longer = id.map { own in otherIDs.filter { $0 != own && $0.hasPrefix(own + ".") } } ?? []
        let name = app.name.lowercased()
        var out: [RelatedFile] = []
        var seen = Set<String>()
        for loc in locations {
            guard let items = FS.children(of: FS.url(loc.path)) else { continue }
            for item in items {
                let raw = item.lastPathComponent.lowercased()
                let norm = AppCatalog.normalize(item.lastPathComponent)
                var match = false
                if let id = id, id.count > 4 {
                    match = norm == id || norm.hasPrefix(id + ".")
                    if match && longer.contains(where: { norm == $0 || norm.hasPrefix($0 + ".") }) {
                        match = false
                    }
                }
                if !match, loc.byName, name.count >= 4 {
                    match = (raw as NSString).deletingPathExtension == name
                }
                guard match, !seen.contains(item.path) else { continue }
                seen.insert(item.path)
                let size = avoidContainers && Permissions.isInsideAppContainer(item) ? 0 : FS.size(of: item)
                out.append(RelatedFile(url: item, location: loc.label, size: size, system: loc.system))
            }
        }
        return out.sorted { $0.size > $1.size }
    }
}

@MainActor
final class AppsModel: ObservableObject {
    enum SortOrder: String, CaseIterable, Identifiable {
        case name = "Nombre", size = "Tamaño", lastUsed = "Menos usadas"
        var id: String { rawValue }
    }

    @Published var apps: [InstalledApp] = []
    @Published var sizes: [URL: Int64] = [:]
    @Published var isLoading = false
    @Published var loaded = false
    @Published var selectedID: URL?
    @Published var related: [RelatedFile] = []
    @Published var relatedSelected: Set<URL> = []
    @Published var loadingRelated = false
    @Published var message: String?
    @Published var search = ""
    @Published var sort: SortOrder = .name

    private var sizeTask: Task<Void, Never>?

    var filtered: [InstalledApp] {
        let q = search.trimmingCharacters(in: .whitespaces)
        var list = q.isEmpty ? apps : apps.filter {
            $0.name.localizedCaseInsensitiveContains(q) || ($0.bundleID ?? "").localizedCaseInsensitiveContains(q)
        }
        switch sort {
        case .name:
            break
        case .size:
            list.sort { (sizes[$0.url] ?? -1) > (sizes[$1.url] ?? -1) }
        case .lastUsed:
            list.sort { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        }
        return list
    }

    var selectedApp: InstalledApp? {
        guard let id = selectedID else { return nil }
        return apps.first { $0.url == id }
    }

    var totalAppsSize: Int64 { sizes.values.reduce(0, +) }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        let list = await Task.detached(priority: .userInitiated) { AppCatalog.userApps() }.value
        apps = list
        isLoading = false
        loaded = true
        computeSizes()
    }

    private func computeSizes() {
        sizeTask?.cancel()
        let list = apps.filter { sizes[$0.url] == nil }
        sizeTask = Task { [weak self] in
            for app in list {
                if Task.isCancelled { return }
                let s = await Task.detached(priority: .utility) { FS.size(of: app.url) }.value
                self?.sizes[app.url] = s
            }
        }
    }

    func loadRelated() {
        related = []
        relatedSelected = []
        guard let app = selectedApp else { loadingRelated = false; return }
        loadingRelated = true
        let others = Set(apps.compactMap { $0.bundleID?.lowercased() })
        let avoid = Permissions.avoidAppContainers
        Task {
            let files = await Task.detached(priority: .userInitiated) {
                AppsEngine.relatedFiles(for: app, otherIDs: others, avoidContainers: avoid)
            }.value
            guard self.selectedID == app.url else { return }
            self.related = files
            self.relatedSelected = Set(files.map(\.url))
            self.loadingRelated = false
        }
    }

    func toggleRelated(_ f: RelatedFile) {
        if relatedSelected.contains(f.url) { relatedSelected.remove(f.url) } else { relatedSelected.insert(f.url) }
    }

    var selectedRelatedSize: Int64 {
        related.filter { relatedSelected.contains($0.url) }.reduce(0) { $0 + $1.size }
    }

    func runningInstances(_ app: InstalledApp) -> [NSRunningApplication] {
        guard let id = app.bundleID else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
    }

    func open(_ app: InstalledApp) {
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    /// MacLimpio no se ofrece a desinstalarse a sí misma mientras está abierta.
    func isSelf(_ app: InstalledApp) -> Bool {
        app.url.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
            || (app.bundleID != nil && app.bundleID == Bundle.main.bundleIdentifier)
    }

    /// Desinstala (removeApp = true) o restablece (solo borra los datos relacionados).
    func remove(_ app: InstalledApp, removeApp: Bool) {
        guard !isSelf(app) else { return }
        let chosen = related.filter { relatedSelected.contains($0.url) }
        let running = runningInstances(app)
        running.forEach { $0.terminate() }
        let delay: Double = running.isEmpty ? 0 : 2
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            Task { @MainActor in self.performRemove(app, chosen: chosen, removeApp: removeApp) }
        }
    }

    private func performRemove(_ app: InstalledApp, chosen: [RelatedFile], removeApp: Bool) {
        // Si la app no se cerró (p. ej. tiene documentos sin guardar), no se toca nada.
        if runningInstances(app).contains(where: { !$0.isTerminated }) {
            message = "\(app.name) sigue abierta (quizá tiene documentos sin guardar). Ciérrala y vuelve a intentarlo."
            return
        }
        var urls = chosen.map(\.url)
        if removeApp { urls.insert(app.url, at: 0) }
        let freed = chosen.reduce(0) { $0 + $1.size } + (removeApp ? (sizes[app.url] ?? 0) : 0)

        // Detiene agentes de inicio del usuario antes de moverlos.
        for u in urls where u.path.contains("/Library/LaunchAgents/") && u.path.hasPrefix(FS.home.path) {
            Shell.run("/bin/launchctl", ["bootout", "gui/\(getuid())", u.path], timeout: 10)
        }

        FS.recycle(urls) { [weak self] trashed, error in
            guard let self = self else { return }
            let trashedPaths = Set(trashed.map { $0.standardizedFileURL.path })
            let appGone = trashedPaths.contains(app.url.standardizedFileURL.path)
            if trashed.count == urls.count {
                self.message = removeApp
                    ? "\(app.name) se desinstaló. \(Fmt.bytes(freed)) movidos a la Papelera."
                    : "\(app.name) se restableció. \(Fmt.bytes(freed)) en datos movidos a la Papelera."
            } else {
                var m = "Se movieron \(trashed.count) de \(urls.count) elementos."
                if let e = error { m += " \(e.localizedDescription)" }
                m += " Los restantes pueden requerir permisos de administrador o «Acceso total al disco»."
                self.message = m
            }
            if chosen.contains(where: { $0.system && $0.url.path.contains("/LaunchDaemons/") }) {
                self.message = (self.message ?? "") + " Reinicia el Mac para detener sus servicios en segundo plano."
            }
            if removeApp && appGone {
                self.apps.removeAll { $0.url == app.url }
                self.sizes[app.url] = nil
                self.selectedID = nil
                self.related = []
            } else {
                self.loadRelated()
            }
        }
    }
}
