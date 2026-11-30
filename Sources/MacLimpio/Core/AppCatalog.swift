import Foundation
import AppKit
import CoreServices

/// Una aplicación instalada.
struct InstalledApp: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let name: String
    let bundleID: String?
    let version: String?
    let isAppStore: Bool
    let lastUsed: Date?

    /// Apps de Apple que vienen con el sistema (Safari, etc.) no se pueden desinstalar.
    var isProtected: Bool {
        guard let id = bundleID?.lowercased() else { return false }
        return id.hasPrefix("com.apple.") && !isAppStore
    }

    static func == (a: InstalledApp, b: InstalledApp) -> Bool { a.url == b.url }
    func hash(into h: inout Hasher) { h.combine(url) }
}

enum AppCatalog {
    /// Carpetas donde el usuario instala apps (desinstalables).
    static let userAppFolders = ["/Applications", "~/Applications"]

    /// Carpetas extra que solo se usan para saber qué identificadores existen.
    static let systemAppFolders = ["/System/Applications", "/System/Library/CoreServices"]

    /// Busca .app en las carpetas dadas (hasta 2 niveles, p. ej. /Applications/Utilities).
    static func findApps(in folders: [String]) -> [URL] {
        var result: [URL] = []
        var seen = Set<String>()
        func scan(_ dir: URL, depth: Int) {
            guard let items = FS.children(of: dir) else { return }
            for item in items {
                if item.pathExtension.lowercased() == "app" {
                    let key = item.resolvingSymlinksInPath().path
                    if !seen.contains(key) { seen.insert(key); result.append(item) }
                } else if depth < 2, FS.isDirectory(item), !FS.isSymlink(item) {
                    scan(item, depth: depth + 1)
                }
            }
        }
        for f in folders { scan(FS.url(f), depth: 1) }
        return result
    }

    static func info(for url: URL) -> InstalledApp {
        let bundle = Bundle(url: url)
        let dict = bundle?.infoDictionary ?? [:]
        let fileName = url.deletingPathExtension().lastPathComponent
        let display = FileManager.default.displayName(atPath: url.path)
        let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : (display.isEmpty ? fileName : display)
        let version = (dict["CFBundleShortVersionString"] as? String) ?? (dict["CFBundleVersion"] as? String)
        let receipt = url.appendingPathComponent("Contents/_MASReceipt/receipt")
        return InstalledApp(url: url,
                            name: name,
                            bundleID: bundle?.bundleIdentifier,
                            version: version,
                            isAppStore: FS.exists(receipt),
                            lastUsed: lastUsedDate(url))
    }

    /// Fecha de último uso según Spotlight.
    static func lastUsedDate(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    static func userApps() -> [InstalledApp] {
        findApps(in: userAppFolders)
            .map { info(for: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Todos los bundle IDs conocidos (apps instaladas + apps y ayudantes anidados + procesos activos).
    static func knownIdentifiers(extra: [String] = []) -> Set<String> {
        var ids = Set<String>()
        let apps = findApps(in: userAppFolders + systemAppFolders)
        for app in apps {
            if let id = Bundle(url: app)?.bundleIdentifier { ids.insert(id.lowercased()) }
            // Ayudantes y login items dentro del paquete
            for sub in ["Contents/Library/LoginItems", "Contents/Helpers", "Contents/Library/LaunchServices", "Contents/PlugIns", "Contents/XPCServices"] {
                guard let items = FS.children(of: app.appendingPathComponent(sub)) else { continue }
                for it in items {
                    if let id = Bundle(url: it)?.bundleIdentifier { ids.insert(id.lowercased()) }
                    else { ids.insert(it.deletingPathExtension().lastPathComponent.lowercased()) }
                }
            }
        }
        for e in extra { ids.insert(e.lowercased()) }
        for id in spotlightIdentifiers() { ids.insert(id) }
        if let own = Bundle.main.bundleIdentifier { ids.insert(own.lowercased()) }
        return ids
    }

    /// Identificadores de todas las apps que Spotlight conoce, estén donde estén
    /// (Descargas, discos externos, carpetas propias…), excepto las que están en la Papelera.
    static func spotlightIdentifiers() -> [String] {
        let r = Shell.run("/usr/bin/mdfind", ["kMDItemContentType == 'com.apple.application-bundle'"], timeout: 30)
        guard r.status == 0 else { return [] }
        var ids: [String] = []
        for line in r.output.split(separator: "\n") {
            let path = String(line)
            guard path.hasPrefix("/"), !path.contains("/.Trash/") else { continue }
            if let id = Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier {
                ids.append(id.lowercased())
            }
        }
        return ids
    }

    // MARK: Identificadores tipo "com.empresa.app"

    private static let tlds: Set<String> = ["com", "org", "net", "io", "co", "de", "us", "dev", "app", "me", "cc",
                                            "ru", "uk", "fr", "jp", "cn", "info", "tv", "ch", "nl", "se", "it",
                                            "es", "ca", "au", "at", "be", "br", "cl", "pl", "eu", "ai", "so", "sh"]

    /// Limpia sufijos y prefijos (".plist", "group.", ID de equipo) y pasa a minúsculas.
    static func normalize(_ raw: String) -> String {
        var s = raw.lowercased()
        for ext in [".plist", ".savedstate", ".binarycookies"] where s.hasSuffix(ext) {
            s = String(s.dropLast(ext.count))
        }
        if s.hasPrefix("group.") { s = String(s.dropFirst(6)) }
        let parts = s.split(separator: ".")
        if parts.count > 3, parts[0].count == 10,
           parts[0].allSatisfy({ $0.isLetter || $0.isNumber }),
           parts[0].contains(where: { $0.isNumber }) {
            s = parts.dropFirst().joined(separator: ".")
        }
        return s
    }

    static func isReverseDNS(_ id: String) -> Bool {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.allSatisfy({ !$0.isEmpty }) else { return false }
        let first = String(parts[0])
        return tlds.contains(first) || first.count == 2
    }

    static func isAppleIdentifier(_ id: String) -> Bool {
        id.hasPrefix("com.apple.") || id.hasPrefix("apple.") || id.hasPrefix("systemgroup.com.apple")
    }

    static func vendor(_ id: String) -> String {
        id.split(separator: ".").prefix(2).joined(separator: ".")
    }

    static func matchesInstalled(_ id: String, installed: Set<String>) -> Bool {
        if installed.contains(id) { return true }
        for i in installed where id.hasPrefix(i + ".") || i.hasPrefix(id + ".") {
            return true
        }
        return false
    }
}
