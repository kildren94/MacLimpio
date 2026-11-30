import Foundation

struct MaintenanceTask: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let admin: Bool
    let command: String
    var note: String? = nil
    /// Si tiene texto, se pide confirmación antes de ejecutar (tareas irreversibles o que interrumpen lo que haces).
    var confirm: String? = nil
}

enum TaskState: Equatable {
    case idle, running
    case done(String)
    case failed(String)
}

enum MaintenanceCatalog {
    static let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    static func firstExisting(_ paths: [String]) -> String? {
        paths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func available() -> [MaintenanceTask] {
        var list: [MaintenanceTask] = [
            MaintenanceTask(id: "purge", title: "Liberar memoria RAM",
                            detail: "Vacía la memoria inactiva y las cachés de disco. Útil cuando el Mac va lento después de usar apps pesadas.",
                            icon: "memorychip", admin: true, command: "/usr/sbin/purge"),
            MaintenanceTask(id: "dns", title: "Vaciar caché DNS",
                            detail: "Soluciona páginas que no cargan o cargan una versión antigua tras cambiar de red.",
                            icon: "network", admin: true,
                            command: "/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder"),
            MaintenanceTask(id: "spotlight", title: "Reindexar Spotlight",
                            detail: "Reconstruye el índice de búsqueda. Úsalo si Spotlight no encuentra archivos o si «mds» consume mucha CPU sin parar.",
                            icon: "magnifyingglass", admin: true, command: "/usr/bin/mdutil -E /",
                            note: "Durante la próxima hora la búsqueda puede estar incompleta y el Mac algo más ocupado.",
                            confirm: "Spotlight volverá a indexar todo el disco. Durante un rato la búsqueda estará incompleta y el Mac usará más CPU y batería."),
            MaintenanceTask(id: "launchservices", title: "Reparar el menú «Abrir con»",
                            detail: "Reconstruye la base de Launch Services: elimina apps duplicadas o desaparecidas del menú «Abrir con».",
                            icon: "list.bullet.rectangle", admin: false,
                            command: "'\(lsregister)' -kill -r -domain local -domain system -domain user 2>/dev/null || ('\(lsregister)' -delete; '\(lsregister)' -r -f -domain local -domain system -domain user)"),
            MaintenanceTask(id: "quicklook", title: "Restablecer Vista rápida",
                            detail: "Borra las miniaturas guardadas y recarga los complementos de Vista rápida (barra espaciadora).",
                            icon: "eye", admin: false, command: "/usr/bin/qlmanage -r cache; /usr/bin/qlmanage -r"),
            MaintenanceTask(id: "dock", title: "Reiniciar Dock y Finder",
                            detail: "Arregla íconos que no se actualizan, el Dock congelado o ventanas del Finder que no responden.",
                            icon: "arrow.clockwise.circle", admin: false, command: "/usr/bin/killall Dock; /usr/bin/killall Finder; exit 0",
                            confirm: "Se cerrarán todas las ventanas del Finder y el Dock se reiniciará. Las apps abiertas no se cierran.")
        ]

        if FileManager.default.isExecutableFile(atPath: "/usr/sbin/periodic") {
            list.insert(MaintenanceTask(id: "periodic", title: "Ejecutar scripts de mantenimiento",
                                        detail: "Las tareas diarias, semanales y mensuales de macOS: rotan registros y borran temporales viejos.",
                                        icon: "calendar", admin: true, command: "/usr/sbin/periodic daily weekly monthly"),
                        at: min(3, list.count))
        }

        let simulators = FS.url("~/Library/Developer/CoreSimulator/Devices")
        if FS.exists(simulators), FileManager.default.isExecutableFile(atPath: "/usr/bin/xcrun") {
            list.append(MaintenanceTask(id: "simctl", title: "Eliminar simuladores no disponibles",
                                        detail: "Borra los simuladores de iOS de versiones que ya no tienes instaladas en Xcode.",
                                        icon: "iphone", admin: false, command: "/usr/bin/xcrun simctl delete unavailable",
                                        confirm: "Se borrarán los simuladores de versiones de iOS que ya no tienes en Xcode, con los datos y apps de prueba que contengan. No se puede deshacer."))
        }
        if let docker = firstExisting(["/usr/local/bin/docker", "/opt/homebrew/bin/docker",
                                       "/Applications/Docker.app/Contents/Resources/bin/docker"]) {
            list.append(MaintenanceTask(id: "docker", title: "Limpiar Docker",
                                        detail: "Elimina imágenes, contenedores detenidos, redes y caché de compilación que no se usan.",
                                        icon: "shippingbox", admin: false, command: "'\(docker)' system prune -af",
                                        note: "Docker Desktop debe estar abierto. Los volúmenes con datos no se tocan.",
                                        confirm: "Se borrarán todas las imágenes de Docker que no use ningún contenedor y los contenedores detenidos. Tendrás que volver a descargarlas. No se puede deshacer."))
        }
        return list
    }
}

@MainActor
final class MaintenanceModel: ObservableObject {
    @Published var tasks: [MaintenanceTask] = MaintenanceCatalog.available()
    @Published var states: [String: TaskState] = [:]

    func state(_ t: MaintenanceTask) -> TaskState { states[t.id] ?? .idle }

    func run(_ t: MaintenanceTask) {
        guard state(t) != .running else { return }
        states[t.id] = .running
        Task {
            let r = await Task.detached(priority: .userInitiated) {
                t.admin ? Admin.run(t.command) : Admin.runUser(t.command)
            }.value
            let out = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.admin && Admin.wasCancelled(r) {
                states[t.id] = .idle
            } else if r.status == 0 {
                states[t.id] = .done(Self.summary(for: t, output: out))
            } else {
                states[t.id] = .failed(out.isEmpty ? "Terminó con código \(r.status)." : String(out.suffix(300)))
            }
        }
    }

    private static func summary(for t: MaintenanceTask, output: String) -> String {
        if t.id == "docker", let line = output.split(separator: "\n").last(where: { $0.contains("reclaimed") }) {
            return "Listo. " + line.replacingOccurrences(of: "Total reclaimed space:", with: "Espacio recuperado:")
        }
        return "Listo · " + Fmt.relative(Date())
    }
}
