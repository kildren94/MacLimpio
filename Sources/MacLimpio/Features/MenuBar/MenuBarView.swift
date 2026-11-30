import SwiftUI
import AppKit

struct MenuBarView: View {
    @ObservedObject var state: AppState
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var cleaner: CleanerModel
    @ObservedObject var processes: ProcessesModel
    /// Limpiar desde la barra de menú pide un segundo clic de confirmación.
    @State private var confirmingClean = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "sparkles").foregroundColor(.accentColor)
                Text("MacLimpio").font(.headline)
                Spacer()
                Button {
                    state.openMainWindow()
                } label: {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(.borderless)
                .help("Abrir la ventana principal")
            }

            meter(title: "Disco", icon: "internaldrive",
                  value: "\(Fmt.bytes(monitor.disk.available)) libres",
                  fraction: monitor.disk.usedFraction)
            meter(title: "Memoria", icon: "memorychip",
                  value: "\(Fmt.bytes(Int64(monitor.memUsed))) de \(Fmt.bytes(Int64(monitor.memTotal)))",
                  fraction: monitor.memFraction)
            meter(title: "CPU", icon: "cpu",
                  value: "\(Int(monitor.cpu * 100)) %",
                  fraction: monitor.cpu)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Lo que más consume").font(.caption).foregroundColor(.secondary)
                ForEach(processes.groups.sorted { $0.memBytes > $1.memBytes }.prefix(4)) { g in
                    HStack(spacing: 8) {
                        ProcessIcon(group: g, size: 16)
                        Text(g.name).lineLimit(1)
                        Spacer()
                        Text(Fmt.bytes(g.memBytes)).font(.caption).monoDigits().foregroundColor(.secondary)
                        Text(String(format: "%.0f %%", g.cpu)).font(.caption).monoDigits()
                            .foregroundColor(.secondary).frame(width: 42, alignment: .trailing)
                    }
                }
                if processes.groups.isEmpty {
                    Text("Cargando…").font(.caption).foregroundColor(.secondary)
                }
            }

            Divider()

            quickClean

            Divider()

            HStack {
                Button("Procesos") { state.openMainWindow(at: .procesos) }
                Button("Mapa del disco") { state.openMainWindow(at: .mapa) }
                Spacer()
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .help("Salir de MacLimpio")
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(16)
        .frame(width: 330)
        .onAppear { confirmingClean = false }
    }

    @ViewBuilder
    private var quickClean: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Limpieza rápida").font(.caption).foregroundColor(.secondary)
            if cleaner.isScanning || cleaner.isCleaning {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(cleaner.isCleaning ? "Limpiando…" : cleaner.progressText).font(.caption).lineLimit(1)
                }
            } else if cleaner.hasScanned && !cleaner.selected.isEmpty {
                if confirmingClean {
                    Text(cleaner.moveToTrash
                         ? "¿Mover \(Fmt.bytes(cleaner.selectedSize)) a la Papelera?"
                         : "¿Borrar definitivamente \(Fmt.bytes(cleaner.selectedSize))?")
                        .font(.callout)
                    HStack {
                        Button("Cancelar") { confirmingClean = false }
                        Spacer()
                        Button {
                            confirmingClean = false
                            Task { await cleaner.clean() }
                        } label: {
                            Label("Sí, limpiar", systemImage: "trash")
                        }
                        .prominentButton(.red)
                    }
                } else {
                    Button {
                        confirmingClean = true
                    } label: {
                        Label("Limpiar \(Fmt.bytes(cleaner.selectedSize))", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentButton()
                }
                Text("Cachés, registros y temporales seleccionados en la sección Limpieza.")
                    .font(.caption2).foregroundColor(.secondary)
            } else {
                Button {
                    Task { await cleaner.scan() }
                } label: {
                    Label("Buscar basura", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                if let msg = cleaner.lastMessage {
                    Text(msg).font(.caption2).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func meter(title: String, icon: String, value: String, fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: icon).font(.callout)
                Spacer()
                Text(value).font(.caption).monoDigits().foregroundColor(.secondary)
            }
            UsageBar(fraction: fraction)
        }
    }
}

/// Barra horizontal que cambia de color según el nivel de uso.
struct UsageBar: View {
    let fraction: Double
    var height: CGFloat = 6

    var color: Color {
        fraction > 0.9 ? .red : (fraction > 0.75 ? .orange : .accentColor)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18))
                Capsule().fill(color)
                    .frame(width: max(height, geo.size.width * CGFloat(min(max(fraction, 0), 1))))
            }
        }
        .frame(height: height)
    }
}
