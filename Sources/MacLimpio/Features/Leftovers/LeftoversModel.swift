import Foundation
import AppKit

struct Leftover: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let identifier: String
    let location: String
    let size: Int64
    /// true = no hay ninguna app instalada del mismo desarrollador (muy probablemente huérfano).
    let confident: Bool
}

enum LeftoversEngine {
    /// Carpetas donde las apps dejan datos con su identificador como nombre.
    static let locations: [(path: String, label: String)] = [
        ("~/Library/Application Support", "Application Support"),
        ("~/Library/Caches", "Cachés"),
        ("~/Library/Preferences", "Preferencias"),
        ("~/Library/Containers", "Contenedores"),
        ("~/Library/Group Containers", "Contenedores de grupo"),
        ("~/Library/Saved Application State", "Estado guardado"),
        ("~/Library/HTTPStorages", "HTTPStorages"),
        ("~/Library/WebKit", "WebKit"),
        ("~/Library/Logs", "Registros"),
        ("~/Library/Cookies", "Cookies"),
        ("~/Library/LaunchAgents", "LaunchAgents")
    ]

    static func scan(runningIDs: [String], avoidContainers: Bool) -> [Leftover] {
        let installed = AppCatalog.knownIdentifiers(extra: runningIDs)
        let vendors = Set(installed.map { AppCatalog.vendor($0) })
        var out: [Leftover] = []
        for loc in locations {
            let folder = FS.url(loc.path)
            if avoidContainers && Permissions.isInsideAppContainer(folder) { continue }
            guard let items = FS.children(of: folder) else { continue }
            for item in items {
                let id = AppCatalog.normalize(item.lastPathComponent)
                guard AppCatalog.isReverseDNS(id),
                      !AppCatalog.isAppleIdentifier(id),
                      !AppCatalog.matchesInstalled(id, installed: installed) else { continue }
                var confident = !vendors.contains(AppCatalog.vendor(id))
                // Un agente de inicio cuyo programa todavía existe no es un resto: puede ser
                // una herramienta instalada sin app (VPN, drivers, utilidades de línea de comandos).
                if confident, loc.label == "LaunchAgents", programStillExists(item) { confident = false }
                out.append(Leftover(url: item, identifier: id, location: loc.label,
                                    size: FS.size(of: item), confident: confident))
            }
        }
        return out.sorted { ($0.confident ? 1 : 0, $0.size) > ($1.confident ? 1 : 0, $1.size) }
    }

    private static func programStillExists(_ plist: URL) -> Bool {
        guard let dict = NSDictionary(contentsOf: plist) as? [String: Any] else { return true }
        let program = (dict["Program"] as? String) ?? (dict["ProgramArguments"] as? [String])?.first
        guard let p = program else { return false }
        return FS.exists(FS.url(p))
    }
}

@MainActor
final class LeftoversModel: ObservableObject {
    @Published var items: [Leftover] = []
    @Published var selected: Set<URL> = []
    @Published var isScanning = false
    @Published var hasScanned = false
    @Published var message: String?
    @Published var skippedContainers = false

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedSize: Int64 { items.filter { selected.contains($0.url) }.reduce(0) { $0 + $1.size } }

    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        message = nil
        let running = NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier }
        let avoid = Permissions.avoidAppContainers
        skippedContainers = avoid
        let found = await Task.detached(priority: .userInitiated) {
            LeftoversEngine.scan(runningIDs: running, avoidContainers: avoid)
        }.value
        items = found
        selected = Set(found.filter { $0.confident }.map(\.url))
        isScanning = false
        hasScanned = true
    }

    func toggle(_ l: Leftover) {
        if selected.contains(l.url) { selected.remove(l.url) } else { selected.insert(l.url) }
    }

    func removeSelected() {
        let urls = Array(selected)
        let freed = selectedSize
        // Descarga los LaunchAgents antes de moverlos para que dejen de ejecutarse.
        for u in urls where u.path.contains("/LaunchAgents/") {
            Shell.run("/bin/launchctl", ["bootout", "gui/\(getuid())", u.path], timeout: 10)
        }
        FS.recycle(urls) { [weak self] trashed, error in
            guard let self = self else { return }
            if trashed.count == urls.count {
                self.message = "Se movieron \(trashed.count) elementos (\(Fmt.bytes(freed))) a la Papelera."
            } else {
                self.message = "Se movieron \(trashed.count) de \(urls.count) elementos. Algunos están protegidos por macOS" +
                    (error.map { " (\($0.localizedDescription))" } ?? "") + "."
            }
            Task { await self.scanKeepingMessage() }
        }
    }

    private func scanKeepingMessage() async {
        let msg = message
        await scan()
        message = msg
    }
}
