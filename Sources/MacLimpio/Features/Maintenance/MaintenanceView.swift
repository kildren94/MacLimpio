import SwiftUI

struct MaintenanceView: View {
    @ObservedObject var model: MaintenanceModel
    @State private var pending: MaintenanceTask?

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Mantenimiento",
                          subtitle: "Tareas rápidas que resuelven lentitud y fallos comunes de macOS.",
                          icon: "wrench.and.screwdriver", tint: .appBrown) {
                EmptyView()
            }
            Divider()
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                    ForEach(model.tasks) { t in
                        TaskCard(task: t, state: model.state(t)) {
                            if t.confirm != nil { pending = t } else { model.run(t) }
                        }
                    }
                }
                .padding(20)
                Text("Las tareas marcadas con 🔒 piden tu contraseña de administrador en un diálogo de macOS. MacLimpio nunca ve ni guarda tu contraseña.")
                    .font(.caption).foregroundColor(.secondary)
                    .padding(.horizontal, 20).padding(.bottom, 20)
            }
        }
        .alert(item: $pending) { t in
            Alert(title: Text("¿\(t.title)?"),
                  message: Text(t.confirm ?? ""),
                  primaryButton: .destructive(Text("Ejecutar")) { model.run(t) },
                  secondaryButton: .cancel(Text("Cancelar")))
        }
    }
}

private struct TaskCard: View {
    let task: MaintenanceTask
    let state: TaskState
    let run: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: task.icon)
                    .font(.system(size: 20))
                    .foregroundColor(.appBrown)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.appBrown.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.title + (task.admin ? "  🔒" : "")).font(.headline)
                    Text(task.detail).font(.caption).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let note = task.note {
                        Text(note).font(.caption2).foregroundColor(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack {
                status
                Spacer()
                Button(state == .running ? "Ejecutando…" : "Ejecutar", action: run)
                    .disabled(state == .running)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(NSColor.controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.secondary.opacity(0.15)))
    }

    @ViewBuilder
    private var status: some View {
        switch state {
        case .idle:
            EmptyView()
        case .running:
            ProgressView().controlSize(.small)
        case .done(let msg):
            Label(msg, systemImage: "checkmark.circle.fill").font(.caption).foregroundColor(.green).lineLimit(2)
        case .failed(let msg):
            Label(msg, systemImage: "xmark.octagon.fill").font(.caption).foregroundColor(.red).lineLimit(3)
        }
    }
}
