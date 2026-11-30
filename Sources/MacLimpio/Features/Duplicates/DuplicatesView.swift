import SwiftUI

struct DuplicatesView: View {
    @ObservedObject var model: DuplicatesModel
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Duplicados",
                          subtitle: "Archivos idénticos (mismo contenido, aunque tengan otro nombre).",
                          icon: "doc.on.doc", tint: .pink) {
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
                    Image(systemName: "info.circle.fill").foregroundColor(.pink)
                    Text(msg).font(.callout)
                    Spacer()
                    Button { model.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.pink.opacity(0.08)))
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            HStack(spacing: 14) {
                Label(FS.pretty(model.root), systemImage: "folder").font(.caption).foregroundColor(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Picker("Tamaño mínimo", selection: $model.minSizeIndex) {
                    ForEach(DuplicatesModel.sizeOptions.indices, id: \.self) { i in
                        Text(DuplicatesModel.sizeOptions[i].label).tag(i)
                    }
                }
                .frame(width: 200)
                Toggle("Incluir Biblioteca (~/Library)", isOn: $model.includeLibrary)
                    .toggleStyle(.checkbox)
                    .help("Normalmente no conviene: las apps guardan copias que necesitan.")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
            .disabled(model.isScanning)

            Divider()

            if model.isScanning {
                ScanningView(text: model.progressText, progress: model.progress)
            } else if !model.hasScanned {
                EmptyStateView(icon: "doc.on.doc",
                               title: "Encuentra copias repetidas",
                               message: "Compara el contenido real de los archivos (no solo el nombre). Por defecto se marca para borrar todo menos la copia más antigua de cada grupo; nunca podrás borrar todas las copias.")
            } else if model.groups.isEmpty {
                EmptyStateView(icon: "checkmark.seal", title: "Sin duplicados",
                               message: "No se encontraron archivos repetidos con estos filtros.")
            } else {
                HStack {
                    Text("\(model.groups.count) grupos · \(Fmt.bytes(model.totalWasted)) en copias")
                        .font(.callout).bold()
                    Spacer()
                    Button("Marcar todo menos el original") { model.selectAllButOldest() }
                    Button("Desmarcar todo") { model.clearSelection() }
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)

                List {
                    ForEach(model.groups) { g in
                        Section(header: groupHeader(g)) {
                            ForEach(g.files) { f in
                                DupRow(file: f, keep: !model.selected.contains(f.url),
                                       toggle: { model.toggle(f, in: g) })
                            }
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: false))
            }

            ActionBar {
                Text("Ojo: las copias en la nube (iCloud) o en distintas apps pueden ser intencionales.")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                if !model.selected.isEmpty {
                    Text("\(model.selected.count) copias · \(Fmt.bytes(model.selectedSize))").foregroundColor(.secondary)
                }
                Button {
                    confirm = true
                } label: {
                    Label("Mover copias a la Papelera", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
                .disabled(model.selected.isEmpty || model.isScanning)
            }
        }
        .alert("¿Mover \(model.selected.count) copias a la Papelera?", isPresented: $confirm) {
            Button("Mover", role: .destructive) { model.trashSelected() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se conserva al menos un archivo de cada grupo. Liberarás \(Fmt.bytes(model.selectedSize)) al vaciar la Papelera.")
        }
    }

    private func groupHeader(_ g: DuplicateGroup) -> some View {
        HStack {
            Text(g.files.first?.url.lastPathComponent ?? "").lineLimit(1)
            Spacer()
            Text("\(g.files.count) copias de \(Fmt.bytes(g.size))").foregroundColor(.secondary)
        }
        .font(.callout)
    }
}

private struct DupRow: View {
    let file: DupFile
    let keep: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { !keep }, set: { _ in toggle() }))
                .toggleStyle(.checkbox).labelsHidden()
            FileIcon(url: file.url, size: 20)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(file.url.lastPathComponent).lineLimit(1)
                    if keep { Pill(text: "Se conserva", color: .green) }
                }
                Text(FS.pretty(file.url.deletingLastPathComponent()))
                    .font(.caption).foregroundColor(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text("Creado \(Fmt.date(file.created))").font(.caption).foregroundColor(.secondary)
            RevealButton(url: file.url)
        }
        .padding(.vertical, 1)
    }
}
