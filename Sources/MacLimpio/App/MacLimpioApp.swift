import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Necesario cuando se ejecuta con «swift run» fuera de un paquete .app
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let state = AppState.shared
        state.monitor.start()
        state.menuBar.setVisible(state.showMenuBar)
    }

    /// Con el ícono de la barra de menú activo, la app sigue funcionando al cerrar la ventana.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !AppState.shared.showMenuBar
    }
}

@main
struct MacLimpioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("MacLimpio") {
            ContentView()
                .frame(minWidth: 1000, minHeight: 660)
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            SidebarCommands()
        }

        Settings {
            SettingsView()
        }
    }
}

struct ContentView: View {
    @ObservedObject private var state = AppState.shared

    var body: some View {
        NavigationView {
            List {
                ForEach(SidebarItem.groups) { group in
                    if group.title.isEmpty {
                        links(group.items)
                    } else {
                        Section(header: Text(group.title)) {
                            links(group.items)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(minWidth: 200)

            detail(for: .resumen)
        }
    }

    private func links(_ items: [SidebarItem]) -> some View {
        ForEach(items) { item in
            NavigationLink(tag: item, selection: $state.selection) {
                detail(for: item)
            } label: {
                Label(item.title, systemImage: item.icon)
            }
        }
    }

    @ViewBuilder
    private func detail(for item: SidebarItem) -> some View {
        switch item {
        case .resumen:
            DashboardView(state: state, cleaner: state.cleaner, leftovers: state.leftovers, apps: state.apps,
                          security: state.security, duplicates: state.duplicates, monitor: state.monitor,
                          navigate: { state.selection = $0 })
        case .limpieza: CleanerView(model: state.cleaner)
        case .mapa: DiskMapView(model: state.diskMap)
        case .grandes: LargeFilesView(model: state.largeFiles)
        case .duplicados: DuplicatesView(model: state.duplicates)
        case .respaldos: BackupsView(model: state.backups)
        case .residuos: LeftoversView(model: state.leftovers)
        case .apps: AppsView(model: state.apps)
        case .inicio: StartupView(model: state.startup)
        case .procesos: ProcessesView(model: state.processes, monitor: state.monitor)
        case .mantenimiento: MaintenanceView(model: state.maintenance)
        case .bateria: BatteryView(model: state.battery)
        case .seguridad: SecurityView(model: state.security)
        }
    }
}

struct SettingsView: View {
    @ObservedObject private var state = AppState.shared
    @AppStorage(AppState.menuBarKey) private var showMenuBar = true

    var body: some View {
        Form {
            Toggle("Mostrar MacLimpio en la barra de menú", isOn: $showMenuBar)
                .onChange(of: showMenuBar) { on in state.menuBar.setVisible(on) }
            Text("Muestra el espacio libre, la CPU y la RAM, con acceso a una limpieza rápida. Mientras esté activo, la app sigue funcionando aunque cierres la ventana.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 440)
    }
}
