import Foundation

// MARK: - Firma de código y Gatekeeper

struct SignInfo {
    var signed = false
    var valid = false
    var adhoc = false
    var authority: String?
    var teamID: String?

    /// Firmado por Apple (sistema o apps de Apple de la App Store).
    var isAppleSystem: Bool {
        authority == "Software Signing" || authority == "Apple Mac OS Application Signing"
    }

    var summary: String {
        if !signed { return "Sin firma" }
        if adhoc { return "Firma ad-hoc (sin desarrollador identificado)" }
        var s = authority ?? "Firmado"
        if let t = teamID { s += " (\(t))" }
        return s
    }
}

enum CodeSign {
    static func inspect(_ path: String, verify: Bool = true) -> SignInfo {
        var info = SignInfo()
        let d = Shell.run("/usr/bin/codesign", ["-dv", "--verbose=2", path], timeout: 20)
        if d.output.contains("not signed at all") { return info }
        info.signed = d.output.contains("Identifier=")
        for raw in d.output.split(separator: "\n") {
            let line = String(raw)
            if line.hasPrefix("Authority="), info.authority == nil {
                info.authority = String(line.dropFirst("Authority=".count))
            } else if line.hasPrefix("TeamIdentifier=") {
                let v = String(line.dropFirst("TeamIdentifier=".count))
                if v != "not set" { info.teamID = v }
            } else if line.hasPrefix("Signature=adhoc") || (line.hasPrefix("CodeDirectory") && line.contains("adhoc")) {
                info.adhoc = true
            }
        }
        if info.signed && verify {
            info.valid = Shell.run("/usr/bin/codesign", ["--verify", path], timeout: 60).status == 0
        } else {
            info.valid = info.signed
        }
        return info
    }

    struct GatekeeperResult {
        let accepted: Bool
        let source: String?
        let revoked: Bool
        let raw: String
        /// spctl no llegó a dar un veredicto (tiempo agotado u otro error).
        let unknown: Bool
    }

    static func gatekeeper(_ path: String) -> GatekeeperResult {
        let r = Shell.run("/usr/sbin/spctl", ["--assess", "-vv", "--type", "execute", path], timeout: 60)
        var source: String?
        for raw in r.output.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("source=") { source = String(line.dropFirst("source=".count)) }
        }
        let lower = r.output.lowercased()
        return GatekeeperResult(accepted: r.status == 0,
                                source: source,
                                revoked: lower.contains("revoked") || lower.contains("cert_revoked"),
                                raw: r.output,
                                unknown: r.status != 0 && !lower.contains("rejected"))
    }
}

// MARK: - Motor de análisis

enum SecurityEngine {

    // 1. Estado de las protecciones del sistema
    static func protectionStatus() -> [Finding] {
        var out: [Finding] = []

        let gk = Shell.run("/usr/sbin/spctl", ["--status"], timeout: 10).output
        if gk.contains("enabled") {
            out.append(Finding(severity: .ok, category: .protection, title: "Gatekeeper activado",
                               detail: "macOS solo abre apps de desarrolladores identificados o de la App Store."))
        } else if gk.contains("disabled") {
            out.append(Finding(severity: .high, category: .protection, title: "Gatekeeper está desactivado",
                               detail: "Cualquier app descargada puede abrirse sin verificación. Actívalo con: sudo spctl --master-enable",
                               reasons: ["spctl --status: assessments disabled"]))
        }

        let sip = Shell.run("/usr/bin/csrutil", ["status"], timeout: 10).output
        if sip.contains("enabled.") || sip.contains("status: enabled") {
            out.append(Finding(severity: .ok, category: .protection, title: "Protección de integridad del sistema (SIP) activada",
                               detail: "Los archivos del sistema están protegidos contra modificaciones."))
        } else if sip.lowercased().contains("disabled") {
            out.append(Finding(severity: .high, category: .protection, title: "SIP está desactivado",
                               detail: "El sistema queda expuesto a modificaciones. Se reactiva desde el modo de recuperación con «csrutil enable».",
                               reasons: [sip.trimmingCharacters(in: .whitespacesAndNewlines)]))
        }

        let fw = Shell.run("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"], timeout: 10).output
        if fw.contains("enabled") || fw.contains("State = 1") || fw.contains("State = 2") {
            out.append(Finding(severity: .ok, category: .protection, title: "Firewall activado",
                               detail: "Las conexiones entrantes no autorizadas se bloquean."))
        } else if fw.contains("disabled") || fw.contains("State = 0") {
            out.append(Finding(severity: .low, category: .protection, title: "Firewall desactivado",
                               detail: Permissions.isVenturaOrLater
                                ? "Recomendado en redes públicas. Actívalo en Ajustes del Sistema › Red › Firewall."
                                : "Recomendado en redes públicas. Actívalo en Preferencias del Sistema › Seguridad y privacidad › Firewall."))
        }

        let xpCandidates = [
            "/Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist",
            "/Library/Apple/System/Library/CoreServices/XProtect.app/Contents/Info.plist",
            "/private/var/protected/xprotect/XProtect.bundle/Contents/Info.plist"
        ].map { URL(fileURLWithPath: $0) }
        // Se usa la copia más reciente
        let xpPlist = xpCandidates
            .filter { FS.exists($0) }
            .max { (FS.modificationDate($0) ?? .distantPast) < (FS.modificationDate($1) ?? .distantPast) }
        if let xp = xpPlist, let dict = NSDictionary(contentsOf: xp), let v = dict["CFBundleShortVersionString"] as? String {
            let date = FS.modificationDate(xp)
            var detail = "Antimalware integrado de Apple, versión \(v)."
            if let d = date { detail += " Actualizado: \(Fmt.date(d))." }
            let stale = date.map { Date().timeIntervalSince($0) > 120 * 86_400 } ?? false
            out.append(Finding(severity: stale ? .low : .ok, category: .protection,
                               title: stale ? "XProtect lleva tiempo sin actualizarse" : "XProtect activo",
                               detail: stale ? detail + " Activa «Instalar archivos de datos de seguridad» en Actualización de software." : detail))
        }
        return out
    }

    // 2. Indicadores de malware conocido
    static func knownThreats(custom: CustomSignatures) -> [Finding] {
        var out: [Finding] = []
        for sig in KnownThreats.signatures {
            for p in sig.paths {
                let u = FS.url(p)
                guard FS.exists(u) || FS.isSymlink(u) else { continue }
                out.append(Finding(severity: sig.severity, category: .known,
                                   title: "\(sig.name) detectado",
                                   detail: "\(sig.kind). Se encontró un archivo asociado a esta familia.",
                                   reasons: ["Ruta: \(FS.pretty(u))"],
                                   path: u, action: action(for: u)))
            }
        }
        for p in custom.paths {
            let u = FS.url(p)
            guard FS.exists(u) else { continue }
            out.append(Finding(severity: .critical, category: .hashes, title: "Ruta de tu lista de firmas",
                               detail: "Coincide con una ruta agregada a firmas.json.",
                               reasons: ["Ruta: \(FS.pretty(u))"], path: u, action: action(for: u)))
        }
        return out
    }

    static func action(for u: URL) -> FindingAction {
        if u.pathExtension == "plist" && (u.path.contains("/LaunchAgents/") || u.path.contains("/LaunchDaemons/")) {
            return .launchItem(plist: u, userDomain: u.path.hasPrefix(FS.home.path))
        }
        return .file(u)
    }

    // 3. Elementos que se ejecutan al iniciar (persistencia)
    static let interpreters: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "perl", "ruby",
                                            "osascript", "node", "php", "python", "python2", "python3", "tclsh"]
    static let suspiciousTokens = ["curl ", "wget ", "base64", "eval ", "| sh", "|sh", "| bash", "|bash",
                                   "openssl enc", "/dev/tcp", "nc -", "chmod +x", "xattr -d com.apple.quarantine"]

    static func launchItems(custom: CustomSignatures) -> (findings: [Finding], executables: [URL]) {
        let dirs: [(path: String, kind: String, user: Bool)] = [
            ("~/Library/LaunchAgents", "Agente de tu usuario", true),
            ("/Library/LaunchAgents", "Agente para todos los usuarios", false),
            ("/Library/LaunchDaemons", "Servicio del sistema (daemon)", false)
        ]
        let customLabels = Set(custom.labels.map { $0.lowercased() })
        var out: [Finding] = []
        var executables: [URL] = []
        let home = FS.home.path

        for dir in dirs {
            guard let items = FS.children(of: FS.url(dir.path)) else { continue }
            for plist in items where plist.pathExtension.lowercased() == "plist" {
                guard let data = try? Data(contentsOf: plist),
                      let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
                    out.append(Finding(severity: .info, category: .persistence, title: plist.lastPathComponent,
                                       detail: "\(dir.kind) · No se pudo leer el archivo (puede requerir Acceso total al disco).",
                                       path: plist, action: .launchItem(plist: plist, userDomain: dir.user)))
                    continue
                }
                let label = (dict["Label"] as? String) ?? plist.deletingPathExtension().lastPathComponent
                let args = (dict["ProgramArguments"] as? [String]) ?? []
                let program = (dict["Program"] as? String) ?? args.first

                var sev: Severity = .ok
                var reasons: [String] = []
                func flag(_ s: Severity, _ r: String) {
                    reasons.append(r)
                    if s > sev { sev = s }
                }

                if customLabels.contains(label.lowercased()) {
                    flag(.critical, "La etiqueta coincide con tu lista de firmas")
                }

                var signer = ""
                if let program = program {
                    let exe = FS.url(program)
                    let path = exe.path
                    let comps = exe.pathComponents.dropFirst()
                    let hiddenPath = comps.contains(where: { $0.hasPrefix(".") && $0 != "." && $0 != ".." })
                    if hiddenPath {
                        // Muchas herramientas de desarrollo viven en carpetas ocultas (~/.nvm, ~/.local…):
                        // solo es grave si además el programa no tiene firma de un desarrollador.
                        flag(.medium, "Se ejecuta desde una carpeta oculta")
                    }
                    if ["/tmp/", "/private/tmp/", "/var/tmp/", "/private/var/tmp/", "/Users/Shared/"].contains(where: { path.hasPrefix($0) }) {
                        flag(.high, "Se ejecuta desde una carpeta temporal o compartida")
                    }

                    if !FS.exists(exe) {
                        flag(.low, "El programa ya no existe: probablemente es un resto de una app desinstalada")
                    } else {
                        var base = exe.lastPathComponent.lowercased()
                        if base == "env", let real = args.dropFirst().first(where: { !$0.hasPrefix("-") && !$0.contains("=") }) {
                            base = URL(fileURLWithPath: real).lastPathComponent.lowercased()
                        }
                        if interpreters.contains(base) || base.hasPrefix("python") {
                            let joined = args.joined(separator: " ").lowercased()
                            if suspiciousTokens.contains(where: { joined.contains($0) }) {
                                flag(.high, "Ejecuta comandos descargados u ofuscados con \(base)")
                            } else {
                                let script = args.dropFirst().first { $0.hasPrefix("/") || $0.hasPrefix("~") }
                                let inHome = script.map { FS.url($0).path.hasPrefix(home) } ?? false
                                flag(inHome ? .medium : .low, "Ejecuta un script con \(base)" + (script.map { ": \($0)" } ?? ""))
                            }
                            signer = "Script"
                        } else {
                            executables.append(exe)
                            let sig = CodeSign.inspect(path)
                            signer = sig.summary
                            if hiddenPath && (!sig.signed || sig.adhoc) {
                                flag(.high, "Programa sin firma de desarrollador escondido en una carpeta oculta")
                            }
                            if !sig.signed {
                                flag(.medium, "El programa no tiene firma de código")
                            } else if sig.adhoc {
                                flag(.medium, "Firma ad-hoc: el desarrollador no está identificado")
                            } else if !sig.valid {
                                flag(.high, "La firma no es válida: el archivo fue modificado después de firmarse")
                            }
                            if label.lowercased().hasPrefix("com.apple.") && !sig.isAppleSystem {
                                flag(.high, "Usa un nombre de Apple pero no está firmado por Apple")
                            }
                        }
                    }
                } else {
                    flag(.low, "No indica qué programa ejecuta")
                }

                var detail = dir.kind
                if let p = program { detail += " · \(FS.pretty(FS.url(p)))" }
                if !signer.isEmpty { detail += " · \(signer)" }
                if (dict["RunAtLoad"] as? Bool) == true || dict["KeepAlive"] != nil {
                    detail += " · Se inicia automáticamente"
                }
                out.append(Finding(severity: sev, category: .persistence, title: label, detail: detail,
                                   reasons: reasons, path: plist,
                                   action: .launchItem(plist: plist, userDomain: dir.user)))
            }
        }

        if let startup = FS.children(of: URL(fileURLWithPath: "/Library/StartupItems")), !startup.isEmpty {
            for s in startup where !s.lastPathComponent.hasPrefix(".") {
                out.append(Finding(severity: .medium, category: .persistence, title: s.lastPathComponent,
                                   detail: "StartupItem heredado: un mecanismo obsoleto que casi no usan las apps actuales.",
                                   reasons: ["Ubicado en /Library/StartupItems"], path: s, action: .file(s)))
            }
        }
        return (out, executables)
    }

    // 4. Firmas de las apps instaladas (Gatekeeper)
    static func checkApp(_ app: InstalledApp) -> Finding {
        let gk = CodeSign.gatekeeper(app.url.path)
        if gk.accepted {
            return Finding(severity: .ok, category: .apps, title: app.name,
                           detail: "Aprobada por Gatekeeper · \(gk.source ?? "firma válida")",
                           path: app.url, action: .file(app.url))
        }
        if gk.unknown && !gk.revoked {
            return Finding(severity: .info, category: .apps, title: app.name,
                           detail: "No se pudo verificar con Gatekeeper (tardó demasiado o dio un error).",
                           path: app.url, action: .file(app.url))
        }
        let sig = CodeSign.inspect(app.url.path, verify: false)
        var sev: Severity
        let reason: String
        if gk.revoked {
            sev = .critical
            reason = "Apple revocó el certificado del desarrollador (muy común en malware)"
        } else if !sig.signed {
            sev = .high
            reason = "La app no tiene ninguna firma de código"
        } else if sig.adhoc {
            sev = .medium
            reason = "Firma ad-hoc (típico de apps compiladas a mano o de código abierto)"
        } else {
            sev = .medium
            reason = "Gatekeeper la rechaza" + (gk.source.map { ": \($0)" } ?? "")
        }
        if app.isAppStore { sev = min(sev, .low) }
        return Finding(severity: sev, category: .apps, title: app.name,
                       detail: "\(sig.summary) · \(FS.pretty(app.url))",
                       reasons: [reason], path: app.url, action: .file(app.url))
    }

    // 5. Ejecutables escondidos
    static func hiddenExecutables() -> [Finding] {
        var out: [Finding] = []

        // a) Archivos binarios ocultos directamente en tu carpeta personal o en Biblioteca
        for dir in ["~", "~/Library"] {
            for item in FS.children(of: FS.url(dir)) ?? [] where item.lastPathComponent.hasPrefix(".") {
                guard !FS.isDirectory(item), FS.isMachO(item) else { continue }
                out.append(Finding(severity: .high, category: .hidden, title: item.lastPathComponent,
                                   detail: "Programa oculto en \(FS.pretty(item.deletingLastPathComponent()))",
                                   reasons: ["Ejecutable Mach-O con nombre oculto: una técnica común del malware"],
                                   path: item, action: .file(item)))
            }
        }

        // b) Carpetas ocultas con ejecutables dentro (patrón típico de Adload y similares)
        for dir in ["~/Library/Application Support", "~/Library", "/Library/Application Support"] {
            for item in FS.children(of: FS.url(dir)) ?? [] where item.lastPathComponent.hasPrefix(".") {
                guard FS.isDirectory(item), !FS.isSymlink(item), let exe = firstMachO(in: item) else { continue }
                out.append(Finding(severity: .high, category: .hidden, title: item.lastPathComponent,
                                   detail: "Carpeta oculta en \(FS.pretty(item.deletingLastPathComponent())) que contiene un programa",
                                   reasons: ["Ejecutable: \(FS.pretty(exe))"],
                                   path: item, action: .file(item)))
            }
        }

        // c) Binarios sueltos en carpetas compartidas o temporales
        for dir in ["/Users/Shared", "/tmp", "/private/var/tmp"] {
            for item in FS.children(of: URL(fileURLWithPath: dir)) ?? [] {
                guard !FS.isDirectory(item), FS.isMachO(item) else { continue }
                let hidden = item.lastPathComponent.hasPrefix(".")
                out.append(Finding(severity: hidden ? .high : .medium, category: .hidden, title: item.lastPathComponent,
                                   detail: "Programa suelto en \(dir)",
                                   reasons: ["Las apps legítimas rara vez dejan ejecutables en carpetas compartidas o temporales"],
                                   path: item, action: .file(item)))
            }
        }
        return out
    }

    private static func firstMachO(in dir: URL, limit: Int = 300) -> URL? {
        guard let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey],
                                                      options: [], errorHandler: { _, _ in true }) else { return nil }
        var n = 0
        for case let f as URL in en {
            n += 1
            if n > limit || en.level > 4 { break }
            if (try? f.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true, FS.isMachO(f) {
                return f
            }
        }
        return nil
    }

    // 6. Red y sistema: hosts, cron y perfiles
    static func systemChecks() -> [Finding] {
        var out: [Finding] = []

        if let hosts = try? String(contentsOfFile: "/etc/hosts", encoding: .utf8) {
            let defaults: Set<String> = ["localhost", "broadcasthost"]
            var blocks: [String] = []
            var redirects: [String] = []
            for raw in hosts.split(separator: "\n") {
                let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first
                    .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                if line.isEmpty { continue }
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
                guard parts.count >= 2 else { continue }
                let ip = parts[0]
                let names = parts.dropFirst().filter { !defaults.contains($0) }
                if names.isEmpty { continue }
                if ["127.0.0.1", "0.0.0.0", "::1", "::"].contains(ip) || ip.hasPrefix("fe80::") {
                    blocks.append(contentsOf: names)
                } else {
                    redirects.append("\(ip) → \(names.joined(separator: ", "))")
                }
            }
            let hostsURL = URL(fileURLWithPath: "/etc/hosts")
            if !redirects.isEmpty {
                out.append(Finding(severity: .medium, category: .system, title: "Redirecciones en /etc/hosts",
                                   detail: "Algunos dominios se envían a direcciones IP fijas. El malware lo usa para suplantar sitios.",
                                   reasons: Array(redirects.prefix(15)), path: hostsURL))
            }
            if !blocks.isEmpty {
                out.append(Finding(severity: .info, category: .system, title: "Dominios bloqueados en /etc/hosts",
                                   detail: "\(blocks.count) dominio(s) bloqueados. Suele ser un bloqueador de anuncios, pero el malware también bloquea sitios de antivirus.",
                                   reasons: Array(blocks.prefix(15)), path: hostsURL))
            }
        }

        let cron = Shell.run("/usr/bin/crontab", ["-l"], timeout: 10)
        if cron.status == 0 {
            let jobs = cron.output.split(separator: "\n").map(String.init)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("#") }
            for job in jobs {
                let lower = job.lowercased()
                let bad = suspiciousTokens.contains { lower.contains($0) } || lower.contains("http")
                out.append(Finding(severity: bad ? .high : .low, category: .system, title: "Tarea programada (cron)",
                                   detail: job,
                                   reasons: [bad ? "Descarga o ejecuta código de internet" : "Revisa que la reconozcas. Se edita con «crontab -e»."]))
            }
        }

        let prof = Shell.run("/usr/bin/profiles", ["list"], timeout: 15)
        if prof.status == 0, prof.output.contains("profileIdentifier") {
            let ids = prof.output.split(separator: "\n")
                .filter { $0.contains("profileIdentifier") }
                .map { $0.components(separatedBy: "profileIdentifier:").last?.trimmingCharacters(in: .whitespaces) ?? "" }
            out.append(Finding(severity: .low, category: .system, title: "Perfiles de configuración instalados",
                               detail: "Los perfiles pueden cambiar el buscador o el proxy. Si no son de tu trabajo o colegio, revísalos en \(Permissions.settingsName) › \(Permissions.isVenturaOrLater ? "Privacidad y seguridad › Perfiles" : "Perfiles").",
                               reasons: ids))
        }
        return out
    }

    // 7. Extensiones de navegadores basados en Chromium
    static func browserExtensions() -> [Finding] {
        let browsers: [(name: String, path: String)] = [
            ("Google Chrome", "~/Library/Application Support/Google/Chrome"),
            ("Brave", "~/Library/Application Support/BraveSoftware/Brave-Browser"),
            ("Microsoft Edge", "~/Library/Application Support/Microsoft Edge"),
            ("Opera", "~/Library/Application Support/com.operasoftware.Opera"),
            ("Vivaldi", "~/Library/Application Support/Vivaldi")
        ]
        let risky: Set<String> = ["proxy", "nativeMessaging", "debugger", "management", "webRequestBlocking", "declarativeNetRequest"]
        var out: [Finding] = []
        for b in browsers {
            let root = FS.url(b.path)
            guard let profiles = FS.children(of: root) else { continue }
            for profile in profiles where FS.isDirectory(profile) {
                let extDir = profile.appendingPathComponent("Extensions")
                for ext in FS.children(of: extDir) ?? [] where FS.isDirectory(ext) {
                    guard let version = FS.children(of: ext)?.first(where: { FS.isDirectory($0) }) else { continue }
                    let manifestURL = version.appendingPathComponent("manifest.json")
                    guard let data = try? Data(contentsOf: manifestURL),
                          let m = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
                    let name = localizedName(m["name"] as? String ?? ext.lastPathComponent, manifest: m, root: version)
                    let perms = ((m["permissions"] as? [Any]) ?? []).compactMap { $0 as? String }
                        + ((m["host_permissions"] as? [Any]) ?? []).compactMap { $0 as? String }
                    var reasons: [String] = []
                    let allSites = perms.contains("<all_urls>") || perms.contains("*://*/*") || perms.contains("http://*/*")
                    if allSites { reasons.append("Puede leer y modificar todos los sitios web que visitas") }
                    let riskyFound = perms.filter { risky.contains($0) }
                    if !riskyFound.isEmpty { reasons.append("Permisos sensibles: \(riskyFound.joined(separator: ", "))") }
                    let sev: Severity = (allSites && !riskyFound.isEmpty) ? .low : .info
                    let prof = profile.lastPathComponent == "Default" ? "" : " (\(profile.lastPathComponent))"
                    out.append(Finding(severity: sev, category: .extensions, title: name,
                                       detail: "\(b.name)\(prof) · v\(version.lastPathComponent) · ID \(ext.lastPathComponent)",
                                       reasons: reasons, path: ext, action: .file(ext)))
                }
            }
        }
        return out
    }

    private static func localizedName(_ raw: String, manifest: [String: Any], root: URL) -> String {
        guard raw.hasPrefix("__MSG_"), raw.hasSuffix("__") else { return raw }
        let key = String(raw.dropFirst(6).dropLast(2)).lowercased()
        var locales = ["es", "es_419", "en", "en_US"]
        if let d = manifest["default_locale"] as? String { locales.append(d) }
        for loc in locales {
            let f = root.appendingPathComponent("_locales/\(loc)/messages.json")
            guard let data = try? Data(contentsOf: f),
                  let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            for (k, v) in dict where k.lowercased() == key {
                if let msg = (v as? [String: Any])?["message"] as? String { return msg }
            }
        }
        return raw
    }

    // 8. Comparación de hashes SHA-256 con tu lista de firmas
    static func hashScan(hashes: Set<String>, extra: [URL]) -> [Finding] {
        guard !hashes.isEmpty else { return [] }
        var files: [URL] = extra
        let maxSize: Int64 = 300 * 1024 * 1024
        for (dir, depth) in [("~/Downloads", 2), ("~/Desktop", 1), ("/Users/Shared", 2), ("/tmp", 1)] {
            collect(FS.url(dir), depth: depth, into: &files)
        }
        for app in AppCatalog.findApps(in: AppCatalog.userAppFolders) {
            if let exe = Bundle(url: app)?.executableURL { files.append(exe) }
        }
        var out: [Finding] = []
        var seen = Set<String>()
        for f in files {
            let key = f.resolvingSymlinksInPath().path
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            let size = (try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size > 0, Int64(size) <= maxSize, !FS.isDataless(f), let h = FS.sha256(f) else { continue }
            if hashes.contains(h) {
                out.append(Finding(severity: .critical, category: .hashes, title: f.lastPathComponent,
                                   detail: "El archivo coincide con un hash de malware de tu lista de firmas.",
                                   reasons: ["SHA-256: \(h)", "Ruta: \(FS.pretty(f))"],
                                   path: f, action: .file(f)))
            }
        }
        return out
    }

    private static func collect(_ dir: URL, depth: Int, into files: inout [URL]) {
        guard depth > 0, let items = FS.children(of: dir) else { return }
        for i in items {
            if FS.isSymlink(i) { continue }
            if FS.isDirectory(i) {
                if i.pathExtension == "app", let exe = Bundle(url: i)?.executableURL { files.append(exe) }
                else { collect(i, depth: depth - 1, into: &files) }
            } else {
                files.append(i)
            }
        }
    }
}
