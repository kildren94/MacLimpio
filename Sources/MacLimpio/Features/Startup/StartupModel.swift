import Foundation
import AppKit

struct StartupItem: Identifiable {
    enum Kind: String {
        case loginItem = "Ítem de inicio de sesión"
        case userAgent = "Agente de tu usuario"
        case globalAgent = "Agente para todos los usuarios"
        case daemon = "Servicio del sistema"

        var needsAdmin: Bool { self == .daemon }
        var plural: String {
            switch self {
            case .loginItem: return "Ítems de inicio de sesión"
            case .userAgent: return "Agentes de tu usuario"
            case .globalAgent: return "Agentes para todos los usuarios"
            case .daemon: return "Servicios del sistema"
            }
        }
        var order: Int {
            switch self {
            case .loginItem: return 0
            case .userAgent: return 1
            case .globalAgent: return 2
            case .daemon: return 3
            }
        }
    }

    let id: String
    let label: String
    let displayName: String
    let kind: Kind
    let plist: URL?
    let program: String?
    let appURL: URL?
    var enabled: Bool
    var running: Bool
    var isApple: Bool { label.lowercased().hasPrefix("com.apple.") }
}

enum StartupEngine {
    /// Lee "launchctl print-disabled": "etiqueta" => true/disabled (desactivado) o false/enabled.
    static func disabledOverrides(domain: String) -> [String: Bool] {
        let r = Shell.run("/bin/launchctl", ["print-disabled", domain], timeout: 10)
        guard let regex = try? NSRegularExpression(pattern: "\"([^\"]+)\"\\s*=>\\s*(\\w+)") else { return [:] }
        var out: [String: Bool] = [:]
        let ns = r.output as NSString
        for m in regex.matches(in: r.output, range: NSRange(location: 0, length: ns.length)) {
            let label = ns.substring(with: m.range(at: 1))
            let value = ns.substring(with: m.range(at: 2)).lowercased()
            out[label] = (value == "true" || value == "disabled")
        }
        return out
    }

    /// Etiquetas de los agentes del usuario que tienen un proceso en ejecución ahora.
    static func runningLabels() -> Set<String> {
        let r = Shell.run("/bin/launchctl", ["list"], timeout: 10)
        var out = Set<String>()
        for line in r.output.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: "\t")
            if cols.count >= 3, Int(cols[0]) != nil { out.insert(String(cols[2])) }
        }
        return out
    }

    static func appBundle(in program: String?) -> URL? {
        guard let p = program, let r = p.range(of: ".app/") else { return nil }
        return URL(fileURLWithPath: String(p[..<r.lowerBound]) + ".app")
    }

    static func loadLaunchItems() -> [StartupItem] {
        let uid = getuid()
        let userOverrides = disabledOverrides(domain: "gui/\(uid)")
        let systemOverrides = disabledOverrides(domain: "system")
        let running = runningLabels()
        let dirs: [(String, StartupItem.Kind)] = [
            ("~/Library/LaunchAgents", .userAgent),
            ("/Library/LaunchAgents", .globalAgent),
            ("/Library/LaunchDaemons", .daemon)
        ]
        var out: [StartupItem] = []
        for (dir, kind) in dirs {
            for plist in FS.children(of: FS.url(dir)) ?? [] where plist.pathExtension.lowercased() == "plist" {
                guard let dict = NSDictionary(contentsOf: plist) as? [String: Any] else { continue }
                let label = (dict["Label"] as? String) ?? plist.deletingPathExtension().lastPathComponent
                let program = (dict["Program"] as? String) ?? (dict["ProgramArguments"] as? [String])?.first
                let plistDisabled = (dict["Disabled"] as? Bool) ?? false
                let override = kind == .daemon ? systemOverrides[label] : userOverrides[label]
                let enabled = !(override ?? plistDisabled)
                let app = appBundle(in: program)
                let name = app.map { $0.deletingPathExtension().lastPathComponent }
                    ?? program.map { URL(fileURLWithPath: $0).lastPathComponent }
                    ?? label
                out.append(StartupItem(id: kind.rawValue + "|" + label, label: label, displayName: name, kind: kind,
                                       plist: plist, program: program, appURL: app,
                                       enabled: enabled, running: running.contains(label)))
            }
        }
        return out
    }

    /// Ítems de inicio de sesión (Preferencias del Sistema › Usuarios › Ítems de inicio).
    /// Requiere permiso de Automatización para «System Events» (macOS lo pide la primera vez).
    static func loadLoginItems() -> (items: [StartupItem], error: String?) {
        let script = """
        tell application "System Events"
            set out to ""
            repeat with li in login items
                set out to out & (name of li) & "||" & (path of li) & linefeed
            end repeat
            return out
        end tell
        """
        let r = Shell.run("/usr/bin/osascript", ["-e", script], timeout: 20)
        guard r.status == 0 else {
            if r.output.contains("-1743") || r.output.lowercased().contains("not authorized") {
                return ([], "MacLimpio no tiene permiso para leer los ítems de inicio. Actívalo en Preferencias del Sistema › Seguridad y privacidad › Automatización.")
            }
            return ([], nil)
        }
        var out: [StartupItem] = []
        for line in r.output.split(separator: "\n") {
            let parts = line.components(separatedBy: "||")
            guard let name = parts.first, !name.isEmpty else { continue }
            let path = parts.count > 1 ? parts[1] : ""
            out.append(StartupItem(id: "login|" + name, label: name, displayName: name, kind: .loginItem,
                                   plist: nil, program: path, appURL: path.isEmpty ? nil : URL(fileURLWithPath: path),
                                   enabled: true, running: false))
        }
        return (out, nil)
    }

    /// Activa o desactiva un elemento. Devuelve un mensaje de error o nil si todo fue bien.
    static func setEnabled(_ item: StartupItem, _ enable: Bool) -> String? {
        let uid = getuid()
        switch item.kind {
        case .loginItem:
            guard !enable else { return nil }
            let escaped = item.label.replacingOccurrences(of: "\"", with: "\\\"")
            let r = Shell.run("/usr/bin/osascript",
                              ["-e", "tell application \"System Events\" to delete login item \"\(escaped)\""], timeout: 20)
            return r.status == 0 ? nil : r.output
        case .userAgent, .globalAgent:
            let target = "gui/\(uid)/\(item.label)"
            if enable {
                let r = Shell.run("/bin/launchctl", ["enable", target], timeout: 10)
                if let p = item.plist { Shell.run("/bin/launchctl", ["bootstrap", "gui/\(uid)", p.path], timeout: 15) }
                return r.status == 0 ? nil : r.output
            } else {
                let r = Shell.run("/bin/launchctl", ["disable", target], timeout: 10)
                Shell.run("/bin/launchctl", ["bootout", target], timeout: 15)
                return r.status == 0 ? nil : r.output
            }
        case .daemon:
            let label = item.label.replacingOccurrences(of: "'", with: "")
            let plist = (item.plist?.path ?? "").replacingOccurrences(of: "'", with: "")
            let cmd = enable
                ? "/bin/launchctl enable system/'\(label)' && { /bin/launchctl bootstrap system '\(plist)' 2>/dev/null; true; }"
                : "/bin/launchctl disable system/'\(label)' && { /bin/launchctl bootout system/'\(label)' 2>/dev/null; true; }"
            let r = Admin.run(cmd)
            if Admin.wasCancelled(r) { return "Operación cancelada." }
            return r.status == 0 ? nil : r.output
        }
    }
}

@MainActor
final class StartupModel: ObservableObject {
    @Published var items: [StartupItem] = []
    @Published var isLoading = false
    @Published var loaded = false
    @Published var busy: Set<String> = []
    @Published var message: String?
    @Published var loginItemsError: String?
    @Published var showApple = false

    var visible: [StartupItem] {
        items.filter { showApple || !$0.isApple }
    }

    var enabledCount: Int { visible.filter(\.enabled).count }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        let (launch, login) = await Task.detached(priority: .userInitiated) {
            (StartupEngine.loadLaunchItems(), StartupEngine.loadLoginItems())
        }.value
        items = (login.items + launch).sorted {
            $0.kind.order != $1.kind.order ? $0.kind.order < $1.kind.order
                : $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        loginItemsError = login.error
        isLoading = false
        loaded = true
    }

    func set(_ item: StartupItem, enabled: Bool) {
        busy.insert(item.id)
        Task {
            let error = await Task.detached(priority: .userInitiated) { StartupEngine.setEnabled(item, enabled) }.value
            busy.remove(item.id)
            if let e = error, !e.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                message = "«\(item.displayName)»: \(e.trimmingCharacters(in: .whitespacesAndNewlines))"
            } else if item.kind == .loginItem {
                items.removeAll { $0.id == item.id }
                message = "«\(item.displayName)» ya no se abrirá al iniciar sesión."
            } else if let i = items.firstIndex(where: { $0.id == item.id }) {
                items[i].enabled = enabled
                if !enabled { items[i].running = false }
                message = enabled
                    ? "«\(item.displayName)» se activó. Arrancará al iniciar sesión."
                    : "«\(item.displayName)» se desactivó y ya no arrancará solo."
            }
        }
    }
}
