import SwiftUI

struct LargeFilesView: View {
    @ObservedObject var model: LargeFilesModel
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Archivos grandes",
                          subtitle: "Encuentra los archivos que más ocupan y los que llevas tiempo sin abrir.",
                          icon: "doc.richtext", tint: .orange) {
                Button("Elegir carpeta…") { model.chooseRoot() }
                    .disabled(model.isScanning)
                if model.isScanning {
                    Button("Detener") { model.cancel() }
                } else {
                    Button {
                        model.scan()
                    } label: {
                        Label(model.hasScanned ? "Analizar de nuevo" : "Analizar", systemImage: "magnifyingglass")
                    }
                }
            }

            if let msg = model.message {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                    Text(msg).font(.callout)
                    Spacer()
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.1)))
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            HStack(spacing: 14) {
                Label(FS.pretty(model.root), systemImage: "folder").font(.caption).foregroundColor(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Picker("Mayor que", selection: $model.minSizeIndex) {
                    ForEach(LargeFilesModel.sizeOptions.indices, id: \.self) { i in
                        Text(LargeFilesModel.sizeOptions[i].label).tag(i)
                    }
                }
                .frame(width: 170)
                Picker("", selection: $model.ageIndex) {
                    ForEach(LargeFilesModel.ageOptions.indices, id: \.self) { i in
                        Text(LargeFilesModel.ageOptions[i].label).tag(i)
                    }
                }
                .labelsHidden()
                .frame(width: 190)
                Picker("Orden", selection: $model.sort) {
                    ForEach(LargeFilesModel.SortOrder.allCases) { Text($0.rawValue).tag($0) }
                }
                .frame(width: 210)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            Divider()

            if model.isScanning {
                ScanningView(text: "Revisando archivos… \(Fmt.count(model.scanned)) elementos")
            } else if !model.hasScanned {
                EmptyStateView(icon: "doc.richtext",
                               title: "Busca archivos pesados",
                               message: "Videos, imágenes de disco, instaladores y descargas olvidadas suelen ser lo que más espacio ocupa. Las bibliotecas (Fotos, iMovie) aparecen como un solo elemento.")
            } else if model.visible.isEmpty {
                EmptyStateView(icon: "checkmark.seal", title: "Nada con estos filtros",
                               message: "Prueba con un tamaño menor u otra antigüedad.")
            } else {
                List {
                    ForEach(model.visible) { f in
                        LargeFileRow(file: f, selected: model.selected.contains(f.url)) { model.toggle(f) }
                    }
                }
                .insetList(alternating: true)
            }

            ActionBar {
                if model.hasScanned {
                    Text("\(model.visible.count) archivos · \(Fmt.bytes(model.visibleSize))")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if !model.selected.isEmpty {
                    Text("\(model.selected.count) seleccionados · \(Fmt.bytes(model.selectedSize))")
                        .foregroundColor(.secondary)
                }
                Button {
                    confirm = true
                } label: {
                    Label("Mover a la Papelera", systemImage: "trash")
                }
                .prominentButton(.orange)
                .disabled(model.selected.isEmpty)
            }
        }
        .alert(isPresented: $confirm) {
            Alert(title: Text("¿Mover \(model.selected.count) archivo(s) a la Papelera?"),
                  message: Text("Liberarás \(Fmt.bytes(model.selectedSize)) al vaciar la Papelera. Revisa que no sean bibliotecas o proyectos que aún usas."),
                  primaryButton: .destructive(Text("Mover")) { model.trashSelected() },
                  secondaryButton: .cancel(Text("Cancelar")))
        }
    }
}

private struct LargeFileRow: View {
    let file: LargeFile
    let selected: Bool
    let toggle: () -> Void

    private var insideLibrary: Bool { file.url.path.hasPrefix(FS.home.path + "/Library/") }

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { selected }, set: { _ in toggle() }))
                .toggleStyle(.checkbox).labelsHidden()
            FileIcon(url: file.url, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(file.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    if insideLibrary {
                        Pill(text: "Lo usa una app", color: .orange)
                            .help("Está dentro de tu Biblioteca: probablemente lo necesita alguna app. Bórralo solo si sabes qué es.")
                    }
                }
                Text("\(file.kind) · \(FS.pretty(file.url.deletingLastPathComponent()))")
                    .font(.caption).foregroundColor(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.bytes(file.size)).font(.callout).monoDigits()
                Text("Usado \(Fmt.relative(file.lastUsed).lowercased())")
                    .font(.caption2).foregroundColor(.secondary)
            }
            RevealButton(url: file.url)
        }
        .padding(.vertical, 2)
    }
}
