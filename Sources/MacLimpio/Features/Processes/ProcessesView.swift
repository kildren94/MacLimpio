import SwiftUI
import Combine

struct ProcessesView: View {
    @ObservedObject var model: ProcessesModel
    @ObservedObject var monitor: SystemMonitor
    @State private var pendingForce: ProcessGroup?
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Procesos",
                          subtitle: "Apps y procesos ordenados por consumo. Cierra los que estén ralentizando tu Mac.",
                          icon: "cpu", tint: .blue) {
                EmptyView()
            }

            HStack(spacing: 24) {
                gauge(title: "CPU", value: "\(Int(monitor.cpu * 100)) %", fraction: monitor.cpu)
                gauge(title: "Memoria",
                      value: "\(Fmt.bytes(Int64(monitor.memUsed))) de \(Fmt.bytes(Int64(monitor.memTotal)))",
                      fraction: monitor.memFraction)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            if let msg = model.message {
                HStack {
                    Image(systemName: "info.circle.fill").foregroundColor(.blue)
                    Text(msg).font(.callout)
                    Spacer()
                    Button { model.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.blue.opacity(0.08)))
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField("Buscar", text: $model.search).textFieldStyle(.plain)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.1)))
                .frame(maxWidth: 260)
                Picker("Ordenar por", selection: $model.sort) {
                    ForEach(ProcessesModel.SortOrder.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)
                Spacer()
                Toggle("Solo mis procesos", isOn: $model.onlyMine).toggleStyle(.checkbox)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)

            Divider()

            List {
                ForEach(model.visible) { g in
                    ProcessRow(group: g,
                               onQuit: { model.quit(g, force: false) },
                               onForce: { pendingForce = g })
                }
            }
            .insetList(alternating: true)
        }
        .taskCompat { await model.refresh() }
        .onReceive(timer) { _ in Task { await model.refresh() } }
        .alert(item: $pendingForce) { g in
            Alert(title: Text("¿Forzar el cierre de «\(g.name)»?"),
                  message: Text("Se perderán los cambios sin guardar de esta app."),
                  primaryButton: .destructive(Text("Forzar salida")) { model.quit(g, force: true) },
                  secondaryButton: .cancel(Text("Cancelar")))
        }
    }

    private func gauge(title: String, value: String, fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(value).font(.callout).monoDigits().foregroundColor(.secondary)
            }
            UsageBar(fraction: fraction, height: 8)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ProcessIcon: View {
    let group: ProcessGroup
    var size: CGFloat = 22
    var body: some View {
        if let app = group.appURL {
            FileIcon(url: app, size: size)
        } else {
            Image(systemName: "terminal")
                .font(.system(size: size * 0.6))
                .foregroundColor(.secondary)
                .frame(width: size, height: size)
        }
    }
}

private struct ProcessRow: View {
    let group: ProcessGroup
    let onQuit: () -> Void
    let onForce: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            ProcessIcon(group: group, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name).lineLimit(1)
                Text(group.pids.count == 1 ? "PID \(group.pids[0]) · \(group.user)" : "\(group.pids.count) procesos · \(group.user)")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Text(String(format: "%.1f %%", group.cpu))
                .monoDigits()
                .foregroundColor(group.cpu > 80 ? .red : (group.cpu > 30 ? .orange : .secondary))
                .frame(width: 70, alignment: .trailing)
            Text(Fmt.bytes(group.memBytes))
                .monoDigits()
                .foregroundColor(group.memBytes > 2 << 30 ? .orange : .secondary)
                .frame(width: 90, alignment: .trailing)
            HStack(spacing: 6) {
                Button("Salir", action: onQuit)
                Button("Forzar", action: onForce)
            }
            .disabled(!group.canQuit)
            .opacity(hover ? 1 : 0.35)
            .help(group.isSelf ? "Es MacLimpio"
                  : (group.isSystemCritical ? "Proceso interno de macOS: cerrarlo podría cerrar tu sesión"
                  : (group.isOwn ? "Cerrar" : "Proceso del sistema u otro usuario")))
        }
        .padding(.vertical, 2)
        .onHover { hover = $0 }
    }
}
