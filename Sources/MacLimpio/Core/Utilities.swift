import Foundation
import AppKit
import CryptoKit

// MARK: - Sistema de archivos

enum FS {
    static var fm: FileManager { FileManager.default }

    static var home: URL { fm.homeDirectoryForCurrentUser }

    /// Convierte "~/Library/..." en URL absoluta.
    static func url(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    }

    static func exists(_ url: URL) -> Bool {
        fm.fileExists(atPath: url.path)
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink ?? false
    }

    /// Contenido directo de una carpeta (incluye ocultos). Devuelve nil si no hay permiso.
    static func children(of url: URL) -> [URL]? {
        try? fm.contentsOfDirectory(at: url,
                                    includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                                    options: [])
    }

    /// Tamaño ocupado en disco de un archivo o carpeta (recursivo). Ignora errores de permisos.
    static func size(of url: URL) -> Int64 {
        if isSymlink(url) { return 0 }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        if !isDirectory(url) {
            guard let v = try? url.resourceValues(forKeys: keys) else { return 0 }
            return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        guard let en = fm.enumerator(at: url,
                                     includingPropertiesForKeys: Array(keys),
                                     options: [],
                                     errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in en {
            guard let v = try? file.resourceValues(forKeys: keys), v.isRegularFile == true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    static func modificationDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// ¿Es un ejecutable Mach-O (binario nativo de macOS)?
    static func isMachO(_ url: URL) -> Bool {
        guard !isDirectory(url), let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        let bytes = [UInt8](h.readData(ofLength: 4))
        guard bytes.count == 4 else { return false }
        let magic = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
        let known: [UInt32] = [0xfeedface, 0xfeedfacf, 0xcefaedfe, 0xcffaedfe, 0xcafebabe, 0xbebafeca]
        return known.contains(magic)
    }

    /// SHA-256 de un archivo, leído por bloques para no cargarlo entero en memoria.
    static func sha256(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        var finished = false
        while !finished {
            autoreleasepool {
                let chunk = h.readData(ofLength: 1 << 20)
                if chunk.isEmpty { finished = true } else { hasher.update(data: chunk) }
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Ruta legible con "~" en vez de la carpeta personal.
    static func pretty(_ url: URL) -> String {
        let p = url.path
        let h = home.path
        return p.hasPrefix(h) ? "~" + p.dropFirst(h.count) : p
    }

    static func reveal(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// Mueve a la Papelera usando el mismo mecanismo que el Finder
    /// (pide contraseña de administrador si el archivo pertenece al sistema).
    static func recycle(_ urls: [URL], completion: @escaping @MainActor (_ trashed: [URL], _ error: Error?) -> Void) {
        guard !urls.isEmpty else {
            Task { @MainActor in completion([], nil) }
            return
        }
        NSWorkspace.shared.recycle(urls) { result, error in
            let trashed = Array(result.keys)
            Task { @MainActor in
                completion(trashed, error)
            }
        }
    }
}

// MARK: - Formato

enum Fmt {
    static func count(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_CL")
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }

    static func date(_ d: Date?) -> String {
        guard let d = d else { return "—" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_CL")
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: d)
    }

    static func relative(_ d: Date?) -> String {
        guard let d = d else { return "Nunca / desconocido" }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "es_CL")
        f.unitsStyle = .full
        return f.localizedString(for: d, relativeTo: Date())
    }
}

// MARK: - Comandos de terminal

struct ShellResult {
    let status: Int32
    let output: String
}

enum Shell {
    /// Ejecuta un comando y devuelve stdout+stderr combinados.
    @discardableResult
    static func run(_ launchPath: String, _ args: [String], timeout: TimeInterval = 30) -> ShellResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launchPath)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch {
            return ShellResult(status: -1, output: error.localizedDescription)
        }
        let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        timer.cancel()
        return ShellResult(status: p.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }
}

// MARK: - Permisos

enum Permissions {
    /// macOS solo permite leer la base TCC si la app tiene "Acceso total al disco".
    static var hasFullDiskAccess: Bool {
        let probe = FS.url("~/Library/Application Support/com.apple.TCC/TCC.db")
        if let h = try? FileHandle(forReadingFrom: probe) {
            try? h.close()
            return true
        }
        return false
    }

    /// En macOS 14+ leer el contenedor de otra app sin «Acceso total al disco» muestra un aviso
    /// por cada app. En ese caso MacLimpio evita entrar en esas carpetas.
    static var avoidAppContainers: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 14 && !hasFullDiskAccess
    }

    static var containerFolders: [String] {
        [FS.url("~/Library/Containers").path, FS.url("~/Library/Group Containers").path]
    }

    static func isInsideAppContainer(_ url: URL) -> Bool {
        containerFolders.contains { url.path == $0 || url.path.hasPrefix($0 + "/") }
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Disco

struct DiskInfo {
    let total: Int64
    let available: Int64
    var used: Int64 { max(0, total - available) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> DiskInfo {
        let root = URL(fileURLWithPath: "/")
        let v = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let total = Int64(v?.volumeTotalCapacity ?? 0)
        let avail = v?.volumeAvailableCapacityForImportantUsage ?? Int64(v?.volumeAvailableCapacity ?? 0)
        return DiskInfo(total: total, available: avail)
    }
}

extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0 ..< Swift.min($0 + size, count)]) }
    }
}
