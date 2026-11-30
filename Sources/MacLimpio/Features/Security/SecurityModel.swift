import Foundation
import AppKit

@MainActor
final class SecurityModel: ObservableObject {
    @Published var findings: [Finding] = []
    @Published var isScanning = false
    @Published var progress: Double = 0
    @Published var progressText = ""
    @Published var lastScan: Date?
    @Published var message: String?
    @Published var hashCount = SignatureStore.load().sha256.count
    @Published private(set) var ignored: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "ignoredFindings") ?? [])

    /// Hallazgos visibles (sin los ignorados).
    var active: [Finding] { findings.filter { !ignored.contains($0.key) } }

    var problems: [Finding] { active.filter { $0.severity >= .low } }

    var worst: Severity { active.map(\.severity).max() ?? .ok }

    func count(_ s: Severity) -> Int { active.filter { $0.severity == s }.count }

    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        message = nil
        findings = []
        progress = 0
        let custom = SignatureStore.load()
        hashCount = custom.sha256.count

        step("Revisando las protecciones de macOS…", 0.03)
        findings += await Task.detached(priority: .userInitiated) { SecurityEngine.protectionStatus() }.value

        step("Buscando indicadores de malware conocido…", 0.08)
        findings += await Task.detached(priority: .userInitiated) { SecurityEngine.knownThreats(custom: custom) }.value

        step("Analizando elementos de inicio automático…", 0.15)
        let launch = await Task.detached(priority: .userInitiated) { SecurityEngine.launchItems(custom: custom) }.value
        findings += launch.findings

        step("Verificando la firma de cada aplicación (Gatekeeper)…", 0.30)
        let ownApp = Bundle.main.bundleURL.standardizedFileURL
        let apps = await Task.detached(priority: .userInitiated) { AppCatalog.userApps() }.value
            .filter { $0.url.standardizedFileURL != ownApp }
        let chunks = apps.chunked(6)
        for (i, chunk) in chunks.enumerated() {
            let results = await withTaskGroup(of: Finding.self, returning: [Finding].self) { group in
                for app in chunk { group.addTask { SecurityEngine.checkApp(app) } }
                var r: [Finding] = []
                for await f in group { r.append(f) }
                return r
            }
            findings += results
            progress = 0.30 + 0.40 * Double(i + 1) / Double(max(chunks.count, 1))
            progressText = "Verificando aplicaciones… (\(min((i + 1) * 6, apps.count)) de \(apps.count))"
        }

        step("Buscando ejecutables ocultos…", 0.72)
        findings += await Task.detached(priority: .userInitiated) { SecurityEngine.hiddenExecutables() }.value

        step("Revisando red, tareas programadas y perfiles…", 0.80)
        findings += await Task.detached(priority: .userInitiated) { SecurityEngine.systemChecks() }.value

        step("Revisando extensiones de navegador…", 0.86)
        findings += await Task.detached(priority: .userInitiated) { SecurityEngine.browserExtensions() }.value

        if !custom.sha256.isEmpty {
            step("Comparando archivos con \(custom.sha256.count) firmas de malware…", 0.90)
            let hashes = Set(custom.sha256)
            let extra = launch.executables
            findings += await Task.detached(priority: .userInitiated) { SecurityEngine.hashScan(hashes: hashes, extra: extra) }.value
        }

        findings.sort { a, b in
            a.severity != b.severity ? a.severity > b.severity
                : a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        progress = 1
        isScanning = false
        lastScan = Date()
    }

    private func step(_ text: String, _ p: Double) {
        progressText = text
        progress = p
    }

    // MARK: Acciones

    func ignore(_ f: Finding) {
        ignored.insert(f.key)
        UserDefaults.standard.set(Array(ignored), forKey: "ignoredFindings")
    }

    func resetIgnored() {
        ignored = []
        UserDefaults.standard.removeObject(forKey: "ignoredFindings")
    }

    /// Detiene (si es un elemento de inicio) y mueve a la Papelera.
    func remove(_ f: Finding) {
        guard let action = f.action else { return }
        let target: URL
        switch action {
        case let .launchItem(plist, userDomain):
            if userDomain {
                Shell.run("/bin/launchctl", ["bootout", "gui/\(getuid())", plist.path], timeout: 10)
            }
            target = plist
        case let .file(url):
            target = url
        }
        FS.recycle([target]) { [weak self] trashed, error in
            guard let self = self else { return }
            if trashed.isEmpty {
                self.message = "No se pudo mover «\(target.lastPathComponent)» a la Papelera" +
                    (error.map { ": \($0.localizedDescription)" } ?? ".") +
                    " Prueba desde el Finder con «Mostrar en el Finder»."
            } else {
                self.findings.removeAll { $0.id == f.id }
                var msg = "«\(target.lastPathComponent)» se movió a la Papelera."
                if case let .launchItem(_, userDomain) = action, !userDomain {
                    msg += " Reinicia el Mac para detener el servicio por completo."
                }
                self.message = msg
            }
        }
    }

    func importHashes() {
        let panel = NSOpenPanel()
        panel.title = "Importar lista de hashes SHA-256"
        panel.message = "Elige un archivo .txt, .csv o .json que contenga hashes SHA-256 de malware (por ejemplo, una exportación de MalwareBazaar)."
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let added = SignatureStore.importHashes(from: url)
        hashCount = SignatureStore.load().sha256.count
        message = "Se agregaron \(added) hashes nuevos. Total en tu lista: \(hashCount). Vuelve a analizar para usarlos."
    }

    func openSignaturesFolder() {
        if !FS.exists(SignatureStore.fileURL) { SignatureStore.save(SignatureStore.load()) }
        FS.reveal([SignatureStore.fileURL])
    }
}
