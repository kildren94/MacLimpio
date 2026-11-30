import SwiftUI
import AppKit

/// Modelos compartidos entre la ventana principal y el ícono de la barra de menú.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    // Limpieza y seguridad
    let cleaner = CleanerModel()
    let leftovers = LeftoversModel()
    let apps = AppsModel()
    let security = SecurityModel()

    // Espacio
    let diskMap = DiskMapModel()
    let largeFiles = LargeFilesModel()
    let duplicates = DuplicatesModel()
    let backups = BackupsModel()

    // Rendimiento
    let startup = StartupModel()
    let processes = ProcessesModel()
    let maintenance = MaintenanceModel()
    let battery = BatteryModel()
    let monitor = SystemMonitor()

    let menuBar = MenuBarController()

    @Published var selection: SidebarItem? = .resumen

    static let menuBarKey = "showMenuBar"

    var showMenuBar: Bool {
        UserDefaults.standard.object(forKey: Self.menuBarKey) as? Bool ?? true
    }

    /// Lleva la ventana principal al frente (o la vuelve a abrir si se cerró) en la sección indicada.
    func openMainWindow(at item: SidebarItem? = nil) {
        if let item = item { selection = item }
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: {
            $0.title == "MacLimpio" && $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized)
        }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            // Equivale a hacer clic en el Dock: SwiftUI crea una ventana nueva.
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in }
        }
    }
}

enum SidebarItem: String, CaseIterable, Identifiable {
    case resumen
    case limpieza, mapa, grandes, duplicados, respaldos, residuos
    case apps, inicio
    case procesos, mantenimiento, bateria
    case seguridad

    var id: String { rawValue }

    var title: String {
        switch self {
        case .resumen: return "Resumen"
        case .limpieza: return "Limpieza"
        case .mapa: return "Mapa del disco"
        case .grandes: return "Archivos grandes"
        case .duplicados: return "Duplicados"
        case .respaldos: return "Respaldos y snapshots"
        case .residuos: return "Residuos de apps"
        case .apps: return "Aplicaciones"
        case .inicio: return "Inicio automático"
        case .procesos: return "Procesos"
        case .mantenimiento: return "Mantenimiento"
        case .bateria: return "Batería"
        case .seguridad: return "Seguridad"
        }
    }

    var icon: String {
        switch self {
        case .resumen: return "gauge"
        case .limpieza: return "sparkles"
        case .mapa: return "chart.pie"
        case .grandes: return "doc.richtext"
        case .duplicados: return "doc.on.doc"
        case .respaldos: return "externaldrive.badge.timemachine"
        case .residuos: return "tray.full"
        case .apps: return "square.grid.2x2"
        case .inicio: return "power"
        case .procesos: return "cpu"
        case .mantenimiento: return "wrench.and.screwdriver"
        case .bateria: return "battery.100"
        case .seguridad: return "lock.shield"
        }
    }

    static let groups: [SidebarGroup] = [
        SidebarGroup(title: "", items: [.resumen]),
        SidebarGroup(title: "Espacio", items: [.limpieza, .mapa, .grandes, .duplicados, .respaldos, .residuos]),
        SidebarGroup(title: "Aplicaciones", items: [.apps, .inicio]),
        SidebarGroup(title: "Rendimiento", items: [.procesos, .mantenimiento, .bateria]),
        SidebarGroup(title: "Protección", items: [.seguridad])
    ]
}

struct SidebarGroup: Identifiable {
    let title: String
    let items: [SidebarItem]
    var id: String { title }
}
