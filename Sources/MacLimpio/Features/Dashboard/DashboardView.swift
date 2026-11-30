import SwiftUI

struct DashboardView: View {
    @ObservedObject var state: AppState
    @ObservedObject var cleaner: CleanerModel
    @ObservedObject var leftovers: LeftoversModel
    @ObservedObject var apps: AppsModel
    @ObservedObject var security: SecurityModel
    @ObservedObject var duplicates: DuplicatesModel
    @ObservedObject var monitor: SystemMonitor
    let navigate: (SidebarItem) -> Void

    @State private var runningAll = false

    private var disk: DiskInfo { monitor.disk }

    private var busy: Bool {
        runningAll || cleaner.isScanning || leftovers.isScanning || security.isScanning
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MacLimpio").font(.largeTitle).bold()
                        Text("Limpieza, desinstalación y seguridad para tu Mac en un solo lugar.")
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await runAll() }
                    } label: {
                        Label(busy ? "Analizando…" : "Análisis completo", systemImage: "bolt.fill")
                            .padding(.horizontal, 8).padding(.vertical, 4)
                    }
                    .prominentButton()
                    .controlSize(.large)
                    .disabled(busy)
                }

                FullDiskAccessBanner().padding(.horizontal, -20)

                diskCard

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                    card(item: .limpieza, color: .blue,
                         value: cleaner.hasScanned ? Fmt.bytes(cleaner.totalFound) : "—",
                         caption: cleaner.isScanning ? cleaner.progressText
                            : (cleaner.hasScanned ? "en cachés, registros y temporales" : "Sin analizar"))
                    card(item: .residuos, color: .purple,
                         value: leftovers.hasScanned ? "\(leftovers.items.count)" : "—",
                         caption: leftovers.isScanning ? "Analizando…"
                            : (leftovers.hasScanned ? "restos de apps (\(Fmt.bytes(leftovers.totalSize)))" : "Sin analizar"))
                    card(item: .apps, color: .appTeal,
                         value: apps.loaded ? "\(apps.apps.count)" : "—",
                         caption: apps.loaded ? "apps instaladas · \(Fmt.bytes(apps.totalAppsSize))" : "Abre la sección para cargarlas")
                    card(item: .seguridad, color: securityColor,
                         value: security.lastScan == nil ? "—" : "\(security.problems.count)",
                         caption: security.isScanning ? security.progressText : securityCaption)
                    card(item: .duplicados, color: .pink,
                         value: duplicates.hasScanned ? Fmt.bytes(duplicates.totalWasted) : "—",
                         caption: duplicates.isScanning ? duplicates.progressText
                            : (duplicates.hasScanned ? "en \(duplicates.groups.count) grupos de archivos repetidos" : "Sin analizar"))
                    card(item: .procesos, color: monitor.memFraction > 0.85 ? .orange : .blue,
                         value: "\(Int(monitor.memFraction * 100)) % RAM",
                         caption: "CPU al \(Int(monitor.cpu * 100)) % · \(Fmt.bytes(Int64(monitor.memUsed))) de \(Fmt.bytes(Int64(monitor.memTotal))) en uso")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        Text("Atajos:").font(.caption).foregroundColor(.secondary)
                        ForEach([SidebarItem.mapa, .grandes, .respaldos, .inicio, .mantenimiento, .bateria]) { item in
                            Button {
                                navigate(item)
                            } label: {
                                Label(item.title, systemImage: item.icon).font(.caption)
                            }
                        }
                    }
                }

                Text("Nada se elimina sin tu confirmación. Las apps y los residuos se mueven a la Papelera, así que siempre puedes recuperarlos.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(24)
        }
    }

    private var securityColor: Color {
        guard security.lastScan != nil else { return .red }
        return security.worst >= .medium ? security.worst.color : .green
    }

    private var securityCaption: String {
        guard security.lastScan != nil else { return "Sin analizar" }
        switch security.worst {
        case .critical, .high: return "amenazas o riesgos detectados"
        case .medium: return "elementos para revisar"
        default: return "sin amenazas detectadas"
        }
    }

    private var diskCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Disco de arranque", systemImage: "internaldrive").font(.headline)
                Spacer()
                Text("\(Fmt.bytes(disk.available)) libres de \(Fmt.bytes(disk.total))")
                    .foregroundColor(.secondary).monoDigits()
                Button { monitor.update() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Actualizar")
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(LinearGradient(gradient: Gradient(colors: diskColors), startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * disk.usedFraction))
                }
            }
            .frame(height: 12)
            Text("\(Int(disk.usedFraction * 100)) % en uso")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(NSColor.controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.secondary.opacity(0.15)))
    }

    private var diskColors: [Color] {
        disk.usedFraction > 0.9 ? [.orange, .red] : (disk.usedFraction > 0.75 ? [.yellow, .orange] : [.appTeal, .blue])
    }

    private func card(item: SidebarItem, color: Color, value: String, caption: String) -> some View {
        Button {
            navigate(item)
        } label: {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.15))
                    Image(systemName: item.icon).font(.system(size: 20, weight: .semibold)).foregroundColor(color)
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.headline)
                    Text(value).font(.system(size: 26, weight: .bold, design: .rounded)).monoDigits()
                    Text(caption).font(.caption).foregroundColor(.secondary).lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(NSColor.controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.secondary.opacity(0.15)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func runAll() async {
        runningAll = true
        await cleaner.scan()
        await leftovers.scan()
        if !apps.loaded { await apps.load() }
        await security.scan()
        monitor.update()
        runningAll = false
    }
}
