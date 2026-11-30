import Foundation

enum Severity: Int, Comparable, CaseIterable {
    case ok = 0, info, low, medium, high, critical

    static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .ok: return "Sin problemas"
        case .info: return "Información"
        case .low: return "Baja"
        case .medium: return "Revisar"
        case .high: return "Alta"
        case .critical: return "Crítica"
        }
    }
}

enum FindingCategory: String, CaseIterable, Identifiable {
    case protection = "Protecciones de macOS"
    case known = "Amenazas conocidas"
    case persistence = "Inicio automático"
    case apps = "Firmas de aplicaciones"
    case hidden = "Ejecutables ocultos"
    case system = "Red y sistema"
    case extensions = "Extensiones de navegador"
    case hashes = "Firmas personalizadas"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .protection: return "lock.shield"
        case .known: return "ant"
        case .persistence: return "power"
        case .apps: return "checkmark.seal"
        case .hidden: return "eye.slash"
        case .system: return "network"
        case .extensions: return "puzzlepiece"
        case .hashes: return "number"
        }
    }
}

enum FindingAction: Hashable {
    /// Un .plist de LaunchAgents/LaunchDaemons. userDomain = vive en la carpeta del usuario.
    case launchItem(plist: URL, userDomain: Bool)
    /// Un archivo o carpeta cualquiera.
    case file(URL)
}

struct Finding: Identifiable {
    let id = UUID()
    let severity: Severity
    let category: FindingCategory
    let title: String
    let detail: String
    var reasons: [String] = []
    var path: URL? = nil
    var action: FindingAction? = nil

    /// Clave estable para poder "ignorar" un hallazgo entre análisis.
    /// Incluye el título y la ruta (o el detalle) para que «Ignorar» afecte solo a ese hallazgo:
    /// p. ej. ignorar una tarea cron no oculta las demás, ni las redirecciones de /etc/hosts los bloqueos.
    var key: String { category.rawValue + "|" + title + "|" + (path?.path ?? detail) }
}

/// Indicadores de compromiso (IOC) públicos de malware y adware conocido para macOS.
/// No es una base exhaustiva: sirve para detectar familias conocidas y es ampliable
/// con firmas propias (ver SignatureStore).
struct ThreatSignature {
    let name: String
    let kind: String
    let severity: Severity
    let paths: [String]
}

enum KnownThreats {
    static let signatures: [ThreatSignature] = [
        ThreatSignature(name: "Silver Sparrow", kind: "Troyano (descargador)", severity: .critical, paths: [
            "~/Library/._insu",
            "~/Library/Application Support/agent_updater/agent.sh",
            "~/Library/Application Support/verx_updater",
            "~/Library/LaunchAgents/verx.plist",
            "~/Library/LaunchAgents/init_verx.plist"
        ]),
        ThreatSignature(name: "EvilQuest / ThiefQuest", kind: "Ransomware y robo de datos", severity: .critical, paths: [
            "~/Library/AppQuest",
            "/Library/AppQuest",
            "~/Library/LaunchAgents/com.apple.questd.plist",
            "/Library/LaunchDaemons/com.apple.questd.plist"
        ]),
        ThreatSignature(name: "KeRanger", kind: "Ransomware", severity: .critical, paths: [
            "~/Library/kernel_service",
            "~/Library/.kernel_pid",
            "~/Library/.kernel_time",
            "~/Library/.kernel_complete"
        ]),
        ThreatSignature(name: "Keydnap", kind: "Puerta trasera / robo de llavero", severity: .critical, paths: [
            "~/Library/Application Support/com.apple.iCloud.sync.daemon",
            "~/Library/LaunchAgents/com.apple.iCloud.sync.daemon.plist"
        ]),
        ThreatSignature(name: "FruitFly", kind: "Puerta trasera / espionaje", severity: .critical, paths: [
            "~/.client",
            "~/Library/LaunchAgents/com.client.client.plist"
        ]),
        ThreatSignature(name: "Proton (HandBrake troyanizado)", kind: "Troyano de acceso remoto", severity: .critical, paths: [
            "~/Library/RenderFiles/activity_agent.app",
            "~/Library/LaunchAgents/fr.handbrake.activity_agent.plist"
        ]),
        ThreatSignature(name: "OSX.Dok", kind: "Troyano bancario", severity: .critical, paths: [
            "/Users/Shared/AppStore.app"
        ]),
        ThreatSignature(name: "mshelper", kind: "Minero de criptomonedas", severity: .high, paths: [
            "/Library/LaunchDaemons/com.pplauncher.plist",
            "/Library/Application Support/pplauncher"
        ]),
        ThreatSignature(name: "Genieo", kind: "Adware (secuestro del navegador)", severity: .high, paths: [
            "/Applications/Genieo.app",
            "~/Library/Application Support/Genieo",
            "/Library/Frameworks/GenieoExtra.framework",
            "~/Library/LaunchAgents/com.genieo.engine.plist",
            "~/Library/LaunchAgents/com.genieo.completer.update.plist",
            "/Library/LaunchAgents/com.genieoinnovation.macextension.plist",
            "/Library/PrivilegedHelperTools/com.genieoinnovation.macextension.client"
        ]),
        ThreatSignature(name: "VSearch / Downlite", kind: "Adware", severity: .high, paths: [
            "/Library/Application Support/VSearch",
            "/Library/LaunchAgents/com.vsearch.agent.plist",
            "/Library/LaunchDaemons/com.vsearch.daemon.plist",
            "/Library/LaunchDaemons/com.vsearch.helper.plist",
            "/Library/PrivilegedHelperTools/Jack",
            "/Library/LaunchDaemons/Jack.plist"
        ]),
        ThreatSignature(name: "Conduit / Trovi / Search Protect", kind: "Adware (secuestro del navegador)", severity: .high, paths: [
            "/Library/Application Support/Conduit",
            "/Library/InputManagers/CTLoader",
            "~/Library/Internet Plug-Ins/ConduitNPAPIPlugin.plugin",
            "~/Library/Internet Plug-Ins/TroviNPAPIPlugin.plugin",
            "/Applications/SearchProtect.app",
            "~/Library/Application Support/Trovi"
        ]),
        ThreatSignature(name: "MacKeeper", kind: "Programa potencialmente no deseado", severity: .medium, paths: [
            "/Applications/MacKeeper.app",
            "~/Library/Application Support/MacKeeper Helper"
        ])
    ]
}

// MARK: - Firmas personalizadas

struct CustomSignatures: Codable {
    var sha256: [String] = []
    var paths: [String] = []
    var labels: [String] = []
}

enum SignatureStore {
    static var folder: URL { FS.url("~/Library/Application Support/MacLimpio") }
    static var fileURL: URL { folder.appendingPathComponent("firmas.json") }

    static func load() -> CustomSignatures {
        guard let data = try? Data(contentsOf: fileURL),
              let s = try? JSONDecoder().decode(CustomSignatures.self, from: data) else {
            return CustomSignatures()
        }
        return s
    }

    static func save(_ s: CustomSignatures) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(s) { try? data.write(to: fileURL, options: .atomic) }
    }

    /// Importa todos los hashes SHA-256 (64 caracteres hex) que aparezcan en un archivo de texto/CSV,
    /// p. ej. una exportación de MalwareBazaar. Devuelve cuántos hashes nuevos se agregaron.
    static func importHashes(from url: URL) -> Int {
        let decoded = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1))
        guard let text = decoded,
              let regex = try? NSRegularExpression(pattern: "\\b[A-Fa-f0-9]{64}\\b") else { return 0 }
        let ns = text as NSString
        let found = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range).lowercased() }
        var s = load()
        let before = Set(s.sha256)
        let merged = before.union(found)
        s.sha256 = merged.sorted()
        save(s)
        return merged.count - before.count
    }
}
