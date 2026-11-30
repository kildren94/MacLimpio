import SwiftUI

struct LeftoversView: View {
    @ObservedObject var model: LeftoversModel
    @State private var confirm = false
    @State private var onlyConfident = false

    private var visible: [Leftover] {
        onlyConfident ? model.items.filter { $0.confident } : model.items
    }

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Archivos residuales",
                          subtitle: "Datos que dejaron apps que ya no están instaladas.",
                          icon: "tray.full", tint: .purple) {
                Button {
                    Task { await model.scan() }
                } label: {
                    Label(model.hasScanned ? "Analizar de nuevo" : "Analizar", systemImage: "magnifyingglass")
                }
                .disabled(model.isScanning)
            }

            if let msg = model.message {
                HStack {
                    Image(systemName: "info.circle.fill").foregroundColor(.purple)
                    Text(msg).font(.callout)
                    Spacer()
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.purple.opacity(0.1)))
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            Divider()

            if model.isScanning {
                ScanningView(text: "Comparando tus carpetas de Biblioteca con las apps instaladas…")
            } else if !model.hasScanned {
                EmptyStateView(icon: "tray.full",
                               title: "Busca restos de apps desinstaladas",
                               message: "Cuando arrastras una app a la Papelera, sus preferencias, cachés y contenedores se quedan en ~/Library. Aquí puedes encontrarlos y moverlos a la Papelera.")
            } else if model.items.isEmpty {
                EmptyStateView(icon: "checkmark.seal", title: "Sin residuos", message: "No se encontraron restos de apps desinstaladas.")
            } else {
                HStack(spacing: 14) {
                    Label("Alta confianza: no hay ninguna app del mismo desarrollador", systemImage: "circle.fill")
                        .foregroundColor(.purple)
                    Label("Revisar: el desarrollador tiene otras apps instaladas", systemImage: "circle.fill")
                        .foregroundColor(.orange)
                    Spacer()
                    Toggle("Solo alta confianza", isOn: $onlyConfident).toggleStyle(.checkbox)
                        .onChange(of: onlyConfident) { on in
                            if on {
                                let keep = Set(model.items.filter { $0.confident }.map(\.url))
                                model.selected = model.selected.intersection(keep)
                            }
                        }
                }
                .font(.caption)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)

                if model.skippedContainers {
                    Text("No se revisaron los contenedores de apps: activa «Acceso total al disco» para incluirlos sin que macOS te pida permiso por cada app.")
                        .font(.caption).foregroundColor(.orange)
                        .padding(.horizontal, 20).padding(.bottom, 6)
                }

                List {
                    ForEach(visible) { item in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(get: { model.selected.contains(item.url) },
                                                     set: { _ in model.toggle(item) }))
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                            FileIcon(url: item.url, size: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.identifier).lineLimit(1)
                                    Pill(text: item.confident ? "Alta confianza" : "Revisar",
                                         color: item.confident ? .purple : .orange)
                                }
                                Text("\(item.location) · \(FS.pretty(item.url))")
                                    .font(.caption).foregroundColor(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Text(Fmt.bytes(item.size)).monoDigits().foregroundColor(.secondary)
                            RevealButton(url: item.url)
                        }
                        .padding(.vertical, 2)
                    }
                }
                .insetList(alternating: true)
            }

            ActionBar {
                Text("Los elementos se mueven a la Papelera: si algo falla, puedes devolverlos.")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                if model.hasScanned {
                    Text("\(model.selected.count) seleccionados · \(Fmt.bytes(model.selectedSize))")
                        .foregroundColor(.secondary)
                }
                Button {
                    confirm = true
                } label: {
                    Label("Mover a la Papelera", systemImage: "trash")
                }
                .prominentButton(.purple)
                .disabled(model.selected.isEmpty || model.isScanning)
            }
        }
        .alert(isPresented: $confirm) {
            Alert(title: Text("¿Mover \(model.selected.count) elementos a la Papelera?"),
                  message: Text("Revisa los marcados como «Revisar»: podrían pertenecer a un componente de otra app del mismo desarrollador."),
                  primaryButton: .destructive(Text("Mover")) { model.removeSelected() },
                  secondaryButton: .cancel(Text("Cancelar")))
        }
    }
}
