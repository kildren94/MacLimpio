import SwiftUI

struct StartupView: View {
    @ObservedObject var model: StartupModel
    @State private var pendingRemoval: StartupItem?

    private let kinds: [StartupItem.Kind] = [.loginItem, .userAgent, .globalAgent, .daemon]

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Inicio automático",
                          subtitle: "Lo que se abre solo al encender el Mac. Menos elementos = arranque más rápido y más RAM libre.",
                          icon: "power", tint: .green) {
                if model.loaded {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(model.enabledCount) activos").font(.headline)
                        Text("de \(model.visible.count)").font(.caption).foregroundColor(.secondary)
                    }
                }
                Button {
                    Task { await model.load() }
                } label: {
                    Label("Actualizar", systemImage: "arrow.clockwise")
                }
                .disabled(model.isLoading)
            }

            if let msg = model.message {
                HStack {
                    Image(systemName: "info.circle.fill").foregroundColor(.green)
                    Text(msg).font(.callout)
                    Spacer()
                    Button { model.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.1)))
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            Divider()

            if model.isLoading && !model.loaded {
                ScanningView(text: "Revisando qué se inicia con tu Mac…")
            } else {
                List {
                    ForEach(kinds, id: \.self) { kind in
                        let items = model.visible.filter { $0.kind == kind }
                        Section(header: header(kind)) {
                            if kind == .loginItem, let err = model.loginItemsError {
                                Text(err).font(.caption).foregroundColor(.orange)
                            } else if items.isEmpty {
                                Text("Ninguno").font(.caption).foregroundColor(.secondary)
                            }
                            ForEach(items) { item in
                                StartupRow(item: item, busy: model.busy.contains(item.id)) { on in
                                    if item.kind == .loginItem { pendingRemoval = item } else { model.set(item, enabled: on) }
                                }
                            }
                        }
                    }
                }
                .insetList(alternating: false)
            }

            ActionBar {
                Text("Desactivar no borra nada: puedes volver a activarlo cuando quieras. Evita desactivar antivirus, VPN o drivers que uses.")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Toggle("Mostrar elementos de Apple", isOn: $model.showApple).toggleStyle(.checkbox)
            }
        }
        .taskCompat { if !model.loaded { await model.load() } }
        .alert(item: $pendingRemoval) { item in
            Alert(title: Text("¿Quitar «\(item.displayName)» de los ítems de inicio?"),
                  message: Text("La app no se borra; simplemente dejará de abrirse sola al iniciar sesión. Puedes volver a agregarla en \(Permissions.settingsName) › \(Permissions.isVenturaOrLater ? "General › Ítems de inicio" : "Usuarios y grupos › Ítems de inicio")."),
                  primaryButton: .destructive(Text("Quitar")) { model.set(item, enabled: false) },
                  secondaryButton: .cancel(Text("Cancelar")))
        }
    }

    private func header(_ kind: StartupItem.Kind) -> some View {
        HStack {
            Text(kind.plural).font(.headline)
            if kind.needsAdmin { Pill(text: "requiere contraseña", color: .orange) }
        }
    }
}

private struct StartupRow: View {
    let item: StartupItem
    let busy: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let app = item.appURL, FS.exists(app) {
                FileIcon(url: app, size: 26)
            } else {
                Image(systemName: item.kind == .daemon ? "gearshape.2" : "gearshape")
                    .font(.title3).foregroundColor(.secondary).frame(width: 26)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.displayName).lineLimit(1)
                    if item.running { Pill(text: "En ejecución", color: .green) }
                    if item.isApple { Pill(text: "Apple", color: .gray) }
                }
                Text(item.kind == .loginItem ? (item.program ?? "") : item.label)
                    .font(.caption).foregroundColor(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if busy {
                ProgressView().controlSize(.small)
            }
            if let plist = item.plist {
                RevealButton(url: plist)
            }
            if item.kind == .loginItem {
                Button("Quitar") { onChange(false) }.disabled(busy)
            } else {
                Toggle("", isOn: Binding(get: { item.enabled }, set: { onChange($0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .disabled(busy || item.isApple)
                    .help(item.isApple ? "Componente de macOS: no conviene desactivarlo" : "")
            }
        }
        .padding(.vertical, 3)
        .opacity(item.enabled ? 1 : 0.6)
    }
}
