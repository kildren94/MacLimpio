import SwiftUI

struct BackupsView: View {
    @ObservedObject var model: BackupsModel
    @State private var pendingBackup: DeviceBackup?
    @State private var confirmSnapshots = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Respaldos y snapshots",
                          subtitle: "Copias de iPhone/iPad y snapshots locales de Time Machine: suelen ocupar muchos GB.",
                          icon: "externaldrive.badge.timemachine", tint: .appCyan) {
                Button {
                    Task { await model.load() }
                } label: {
                    Label("Actualizar", systemImage: "arrow.clockwise")
                }
                .disabled(model.isLoading)
            }

            if let msg = model.message {
                HStack {
                    Image(systemName: "info.circle.fill").foregroundColor(.appCyan)
                    Text(msg).font(.callout)
                    Spacer()
                    Button { model.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.appCyan.opacity(0.1)))
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            Divider()

            if model.isLoading && !model.loaded {
                ScanningView(text: "Buscando respaldos y snapshots…")
            } else {
                List {
                    Section(header: Label("Respaldos de iPhone / iPad", systemImage: "ipad").font(.headline)) {
                        if !model.backupsAccessible {
                            Text("macOS no deja leer esta carpeta. Dale «Acceso total al disco» a MacLimpio para ver tus respaldos.")
                                .font(.callout).foregroundColor(.secondary)
                        } else if model.backups.isEmpty {
                            Text("No hay respaldos de dispositivos en este Mac.").font(.callout).foregroundColor(.secondary)
                        }
                        ForEach(model.backups) { b in
                            HStack(spacing: 12) {
                                Image(systemName: (b.model ?? "").lowercased().contains("ipad") ? "ipad" : "iphone")
                                    .font(.title2).foregroundColor(.appCyan).frame(width: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(b.deviceName).font(.headline)
                                        if b.encrypted { Pill(text: "Cifrado", color: .green) }
                                    }
                                    Text([b.model, b.osVersion.map { "iOS/iPadOS \($0)" }, "Respaldo del \(Fmt.date(b.date))"]
                                            .compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(Fmt.bytes(b.size)).font(.headline).monoDigits()
                                RevealButton(url: b.url)
                                Button("Eliminar…") { pendingBackup = b }
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    Section(header: Label("Snapshots locales de Time Machine", systemImage: "clock.arrow.circlepath").font(.headline)) {
                        Text("Time Machine guarda copias instantáneas en tu disco mientras el disco de respaldo no está conectado. macOS las borra solo cuando falta espacio, pero mientras tanto aparecen como espacio ocupado. Espacio «purgable» estimado ahora: \(Fmt.bytes(model.purgeable)).")
                            .font(.caption).foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if model.snapshots.isEmpty {
                            Text("No hay snapshots locales.").font(.callout).foregroundColor(.secondary)
                        }
                        ForEach(model.snapshots) { s in
                            HStack(spacing: 10) {
                                Toggle("", isOn: Binding(get: { model.selectedSnapshots.contains(s.id) },
                                                         set: { _ in model.toggle(s) }))
                                    .toggleStyle(.checkbox).labelsHidden()
                                Image(systemName: "clock").foregroundColor(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(s.date.map { dateTime($0) } ?? s.stamp)
                                    Text(s.name).font(.caption2).foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                        }
                    }
                }
                .insetList(alternating: false)
            }

            ActionBar {
                if model.isDeletingSnapshots {
                    ProgressView().controlSize(.small)
                    Text("Eliminando snapshots…").font(.caption)
                }
                Spacer()
                Button("Seleccionar todos") {
                    model.selectedSnapshots = Set(model.snapshots.map(\.id))
                }
                .disabled(model.snapshots.isEmpty)
                Button {
                    confirmSnapshots = true
                } label: {
                    Label("Eliminar snapshots (\(model.selectedSnapshots.count))", systemImage: "trash")
                }
                .prominentButton(.appCyan)
                .disabled(model.selectedSnapshots.isEmpty || model.isDeletingSnapshots)
            }
            .alert(isPresented: $confirmSnapshots) {
                Alert(title: Text("¿Eliminar \(model.selectedSnapshots.count) snapshot(s)?"),
                      message: Text("Esto no afecta a los respaldos guardados en tu disco de Time Machine. macOS te pedirá tu contraseña de administrador."),
                      primaryButton: .destructive(Text("Eliminar")) { Task { await model.deleteSelectedSnapshots() } },
                      secondaryButton: .cancel(Text("Cancelar")))
            }
        }
        .taskCompat { if !model.loaded { await model.load() } }
        .alert(item: $pendingBackup) { b in
            Alert(title: Text("¿Eliminar el respaldo de «\(b.deviceName)»?"),
                  message: Text("Ocupa \(Fmt.bytes(b.size)) y es del \(Fmt.date(b.date)). Antes de borrarlo, asegúrate de tener un respaldo en iCloud o uno más reciente. Irá a la Papelera."),
                  primaryButton: .destructive(Text("Mover a la Papelera")) { model.trash(b) },
                  secondaryButton: .cancel(Text("Cancelar")))
        }
    }

    private func dateTime(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_CL")
        f.dateStyle = .long
        f.timeStyle = .short
        return f.string(from: d)
    }
}
