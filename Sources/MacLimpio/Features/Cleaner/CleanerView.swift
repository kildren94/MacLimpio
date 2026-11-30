import SwiftUI

struct CleanerView: View {
    @ObservedObject var model: CleanerModel
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Limpieza",
                          subtitle: "Cachés, registros, temporales y otros archivos que ocupan espacio sin necesidad.",
                          icon: "sparkles", tint: .blue) {
                Button {
                    Task { await model.scan() }
                } label: {
                    Label(model.hasScanned ? "Analizar de nuevo" : "Analizar", systemImage: "magnifyingglass")
                }
                .disabled(model.isScanning || model.isCleaning)
            }

            if let msg = model.lastMessage {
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

            Divider()

            if model.isScanning || model.isCleaning {
                ScanningView(text: model.progressText)
            } else if !model.hasScanned {
                EmptyStateView(icon: "sparkles",
                               title: "Listo para analizar",
                               message: "Pulsa «Analizar» para ver cuánto espacio ocupan los archivos prescindibles. Nada se borra sin tu confirmación.")
            } else if model.results.isEmpty {
                EmptyStateView(icon: "checkmark.seal", title: "Todo limpio", message: "No se encontraron archivos para limpiar.")
            } else {
                List {
                    ForEach(model.results) { r in
                        CategoryRow(model: model, result: r)
                    }
                }
                .insetList(alternating: false)
            }

            ActionBar {
                Toggle("Mover a la Papelera (recuperable)", isOn: $model.moveToTrash)
                    .toggleStyle(.checkbox)
                Spacer()
                if model.hasScanned {
                    Text("Seleccionado: ").foregroundColor(.secondary)
                    + Text(Fmt.bytes(model.selectedSize)).bold()
                    + Text(" de \(Fmt.bytes(model.totalFound))").foregroundColor(.secondary)
                }
                Button {
                    confirm = true
                } label: {
                    Label("Limpiar", systemImage: "trash")
                }
                .prominentButton()
                .disabled(model.selected.isEmpty || model.isScanning || model.isCleaning)
            }
        }
        .alert(isPresented: $confirm) {
            Alert(title: Text("¿Limpiar \(Fmt.bytes(model.selectedSize))?"),
                  message: Text(model.moveToTrash
                           ? "Los elementos se moverán a la Papelera (los de la Papelera se borran definitivamente). Te recomendamos cerrar las demás apps antes."
                           : "Los elementos se borrarán definitivamente. Te recomendamos cerrar las demás apps antes."),
                  primaryButton: .destructive(Text("Limpiar")) { Task { await model.clean() } },
                  secondaryButton: .cancel(Text("Cancelar")))
        }
    }
}

private struct CategoryRow: View {
    @ObservedObject var model: CleanerModel
    let result: CategoryResult
    @State private var expanded = false

    private let maxShown = 150

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if result.inaccessible && result.entries.isEmpty {
                Text("macOS no permite leer esta carpeta. Activa «Acceso total al disco» para MacLimpio.")
                    .font(.caption).foregroundColor(.secondary)
            }
            ForEach(result.entries.prefix(maxShown)) { e in
                HStack(spacing: 8) {
                    Toggle("", isOn: Binding(get: { model.selected.contains(e.url) },
                                             set: { _ in model.toggle(e) }))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                    FileIcon(url: e.url, size: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.url.lastPathComponent).lineLimit(1)
                        Text(FS.pretty(e.url.deletingLastPathComponent()))
                            .font(.caption2).foregroundColor(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text(Fmt.bytes(e.size)).monoDigits().foregroundColor(.secondary)
                    RevealButton(url: e.url)
                }
                .padding(.leading, 4)
            }
            if result.entries.count > maxShown {
                Text("… y \(result.entries.count - maxShown) elementos más (más pequeños)")
                    .font(.caption).foregroundColor(.secondary)
            }
        } label: {
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(get: { model.isCategoryOn(result) },
                                         set: { model.setCategory(result, on: $0) }))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .disabled(result.entries.isEmpty)
                Image(systemName: result.category.icon)
                    .frame(width: 22)
                    .foregroundColor(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.category.name).font(.headline)
                    Text(result.category.detail).font(.caption).foregroundColor(.secondary).lineLimit(2)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.bytes(result.total)).font(.headline).monoDigits()
                    Text("\(result.entries.count) elementos").font(.caption).foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }
}
