import SwiftUI

struct AppsView: View {
    @ObservedObject var model: AppsModel

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Aplicaciones",
                          subtitle: "Desinstala apps por completo, junto con sus preferencias, cachés y servicios.",
                          icon: "square.grid.2x2", tint: .appTeal) {
                if model.loaded {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(model.apps.count) apps").font(.headline)
                        Text(Fmt.bytes(model.totalAppsSize)).font(.caption).foregroundColor(.secondary)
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
                    Image(systemName: "info.circle.fill").foregroundColor(.appTeal)
                    Text(msg).font(.callout)
                    Spacer()
                    Button { model.message = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.appTeal.opacity(0.1)))
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            Divider()

            if model.isLoading && !model.loaded {
                ScanningView(text: "Buscando aplicaciones instaladas…")
            } else {
                HSplitView {
                    appList
                        .frame(minWidth: 300, idealWidth: 360, maxWidth: 480)
                    AppDetailView(model: model)
                        .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .taskCompat {
            if !model.loaded { await model.load() }
        }
    }

    private var appList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("Buscar app", text: $model.search)
                    .textFieldStyle(.plain)
                Picker("", selection: $model.sort) {
                    ForEach(AppsModel.SortOrder.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .frame(width: 120)
                .help("Ordenar por")
            }
            .padding(8)
            Divider()
            List(selection: $model.selectedID) {
                ForEach(model.filtered) { app in
                    AppRow(app: app, size: model.sizes[app.url])
                        .tag(app.url)
                }
            }
            .insetList(alternating: false)
            .onChange(of: model.selectedID) { _ in model.loadRelated() }
        }
    }
}

private struct AppRow: View {
    let app: InstalledApp
    let size: Int64?
    var body: some View {
        HStack(spacing: 10) {
            FileIcon(url: app.url, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).lineLimit(1)
                Text("Usada \(Fmt.relative(app.lastUsed).lowercased())")
                    .font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
            if let s = size {
                Text(Fmt.bytes(s)).font(.callout).monoDigits().foregroundColor(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct AppDetailView: View {
    @ObservedObject var model: AppsModel
    @State private var pending: Pending?

    enum Pending: Identifiable {
        case uninstall, reset
        var id: Int { self == .uninstall ? 0 : 1 }
    }

    var body: some View {
        if let app = model.selectedApp {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 16) {
                    FileIcon(url: app.url, size: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(app.name).font(.title2).bold()
                            if app.isAppStore { Pill(text: "App Store", color: .blue) }
                            if app.isProtected { Pill(text: "Sistema", color: .gray) }
                        }
                        Text("Versión \(app.version ?? "—") · \(app.bundleID ?? "sin identificador")")
                            .font(.callout).foregroundColor(.secondary)
                        Text(FS.pretty(app.url)).font(.caption).foregroundColor(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        HStack(spacing: 8) {
                            Button("Abrir") { model.open(app) }
                            Button("Mostrar en el Finder") { FS.reveal([app.url]) }
                        }
                        .padding(.top, 6)
                    }
                    Spacer()
                }
                .padding(20)

                HStack(spacing: 24) {
                    stat("Tamaño de la app", model.sizes[app.url].map(Fmt.bytes) ?? "Calculando…")
                    stat("Datos relacionados", model.loadingRelated ? "Calculando…" : Fmt.bytes(model.related.reduce(0) { $0 + $1.size }))
                    stat("Último uso", Fmt.date(app.lastUsed))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)

                Divider()

                Text("Archivos relacionados").font(.headline).padding(.horizontal, 20).padding(.top, 12)
                Text("Se moverán a la Papelera junto con la app. Desmarca lo que quieras conservar.")
                    .font(.caption).foregroundColor(.secondary).padding(.horizontal, 20).padding(.bottom, 6)

                if model.loadingRelated {
                    ScanningView(text: "Buscando archivos de \(app.name)…")
                } else if model.related.isEmpty {
                    EmptyStateView(icon: "doc.text.magnifyingglass", title: "Sin archivos relacionados",
                                   message: "No se encontraron preferencias ni cachés de esta app en tu Biblioteca.")
                } else {
                    List {
                        ForEach(model.related) { f in
                            HStack(spacing: 8) {
                                Toggle("", isOn: Binding(get: { model.relatedSelected.contains(f.url) },
                                                         set: { _ in model.toggleRelated(f) }))
                                    .toggleStyle(.checkbox).labelsHidden()
                                FileIcon(url: f.url, size: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 6) {
                                        Text(f.url.lastPathComponent).lineLimit(1)
                                        if f.system { Pill(text: "requiere admin", color: .orange) }
                                    }
                                    Text(f.location).font(.caption2).foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(Fmt.bytes(f.size)).monoDigits().foregroundColor(.secondary)
                                RevealButton(url: f.url)
                            }
                        }
                    }
                    .insetList(alternating: true)
                }

                ActionBar {
                    if app.isProtected {
                        Label("Las apps del sistema de Apple no se pueden desinstalar.", systemImage: "lock")
                            .font(.caption).foregroundColor(.secondary)
                    } else if model.isSelf(app) {
                        Label("Para desinstalar MacLimpio, ciérrala y arrástrala a la Papelera.", systemImage: "info.circle")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Restablecer app") { pending = .reset }
                        .help("Borra sus datos y preferencias, pero conserva la app")
                        .disabled(model.relatedSelected.isEmpty || model.loadingRelated || model.isSelf(app))
                    Button {
                        pending = .uninstall
                    } label: {
                        Label("Desinstalar", systemImage: "trash")
                    }
                    .prominentButton(.red)
                    .disabled(app.isProtected || model.isSelf(app) || model.loadingRelated)
                }
            }
            .alert(item: $pending) { p in
                let running = !model.runningInstances(app).isEmpty
                let note = running ? "\n\n\(app.name) está abierta: se cerrará primero." : ""
                switch p {
                case .uninstall:
                    return Alert(title: Text("¿Desinstalar \(app.name)?"),
                                 message: Text("La app y \(model.relatedSelected.count) archivo(s) relacionados (\(Fmt.bytes(model.selectedRelatedSize))) se moverán a la Papelera.\(note)"),
                                 primaryButton: .destructive(Text("Desinstalar")) { model.remove(app, removeApp: true) },
                                 secondaryButton: .cancel(Text("Cancelar")))
                case .reset:
                    return Alert(title: Text("¿Restablecer \(app.name)?"),
                                 message: Text("Se moverán a la Papelera \(model.relatedSelected.count) archivo(s) (\(Fmt.bytes(model.selectedRelatedSize))). La app quedará como recién instalada.\(note)"),
                                 primaryButton: .destructive(Text("Restablecer")) { model.remove(app, removeApp: false) },
                                 secondaryButton: .cancel(Text("Cancelar")))
                }
            }
        } else {
            EmptyStateView(icon: "square.grid.2x2",
                           title: "Elige una aplicación",
                           message: "Selecciona una app de la lista para ver su tamaño, sus archivos relacionados y desinstalarla por completo.")
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.headline).monoDigits()
        }
    }
}
