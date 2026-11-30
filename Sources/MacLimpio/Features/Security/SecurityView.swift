import SwiftUI

extension Severity {
    var color: Color {
        switch self {
        case .ok: return .green
        case .info: return .gray
        case .low: return .yellow
        case .medium: return .orange
        case .high: return .red
        case .critical: return .pink
        }
    }

    var icon: String {
        switch self {
        case .ok: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .low: return "exclamationmark.circle.fill"
        case .medium: return "exclamationmark.triangle.fill"
        case .high, .critical: return "xmark.octagon.fill"
        }
    }
}

struct SecurityView: View {
    @ObservedObject var model: SecurityModel
    @State private var showOK = false
    @State private var category: FindingCategory?
    @State private var pendingRemoval: Finding?

    private var visible: [Finding] {
        model.active.filter { f in
            (showOK || f.severity > .ok) && (category == nil || f.category == category)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Seguridad",
                          subtitle: "Busca malware conocido, programas que se inician solos y apps sin firma válida.",
                          icon: "lock.shield.fill", tint: .red) {
                Menu {
                    Button("Importar hashes de malware…") { model.importHashes() }
                    Button("Abrir mi archivo de firmas (firmas.json)") { model.openSignaturesFolder() }
                    Divider()
                    Button("Volver a mostrar los elementos ignorados") { model.resetIgnored() }
                        .disabled(model.ignored.isEmpty)
                } label: {
                    Label("Firmas", systemImage: "number")
                }
                .frame(width: 110)
                Button {
                    Task { await model.scan() }
                } label: {
                    Label(model.lastScan == nil ? "Analizar" : "Analizar de nuevo", systemImage: "lock.shield.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(model.isScanning)
            }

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

            Divider()

            if model.isScanning {
                ScanningView(text: model.progressText, progress: model.progress)
            } else if model.lastScan == nil {
                EmptyStateView(icon: "lock.shield.fill",
                               title: "Analiza tu Mac",
                               message: "Revisa las protecciones de macOS, busca familias de malware y adware conocidas, programas que se ejecutan al iniciar, ejecutables ocultos, apps con firmas inválidas y extensiones de navegador.\n\nLista de hashes propia: \(model.hashCount) firmas.")
            } else {
                summary
                Divider()
                filters
                if visible.isEmpty {
                    EmptyStateView(icon: "checkmark.shield", title: "Nada que mostrar",
                                   message: showOK ? "No hay elementos en esta categoría." : "No se encontraron problemas en esta categoría. Activa «Mostrar todo» para ver el inventario completo.")
                } else {
                    List {
                        ForEach(FindingCategory.allCases) { cat in
                            let items = visible.filter { $0.category == cat }
                            if !items.isEmpty {
                                Section(header: Label(cat.rawValue, systemImage: cat.icon).font(.headline)) {
                                    ForEach(items) { f in
                                        FindingRow(finding: f,
                                                   onRemove: { pendingRemoval = f },
                                                   onIgnore: { model.ignore(f) })
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: false))
                }
            }
        }
        .alert(item: $pendingRemoval) { f in
            Alert(title: Text("¿Mover «\(f.path?.lastPathComponent ?? f.title)» a la Papelera?"),
                  message: Text(removalMessage(f)),
                  primaryButton: .destructive(Text("Mover a la Papelera")) { model.remove(f) },
                  secondaryButton: .cancel(Text("Cancelar")))
        }
    }

    private func removalMessage(_ f: Finding) -> String {
        if case let .launchItem(_, user)? = f.action {
            return user
                ? "Se detendrá el agente y su archivo de configuración irá a la Papelera. El programa al que apunta no se borra: revísalo con «Mostrar en el Finder»."
                : "Es un elemento del sistema: macOS te pedirá tu contraseña. Reinicia después para detenerlo por completo."
        }
        return "Podrás recuperarlo desde la Papelera si te equivocas."
    }

    private var summary: some View {
        let worst = model.worst
        let title: String
        let subtitle: String
        switch worst {
        case .critical, .high:
            title = "Se detectaron amenazas"
            subtitle = "Revisa los elementos marcados en rojo y elimina los que no reconozcas."
        case .medium:
            title = "Hay elementos para revisar"
            subtitle = "No son necesariamente malware, pero conviene confirmar que los reconoces."
        default:
            title = "No se detectaron amenazas"
            subtitle = "Tu Mac se ve bien según las comprobaciones realizadas."
        }
        return HStack(spacing: 16) {
            Image(systemName: worst >= .medium ? "exclamationmark.shield.fill" : "checkmark.shield.fill")
                .font(.system(size: 40))
                .foregroundColor(worst >= .medium ? worst.color : .green)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title3).bold()
                Text(subtitle).font(.callout).foregroundColor(.secondary)
                if let d = model.lastScan {
                    Text("Último análisis: \(Fmt.relative(d)) · \(model.active.count) elementos revisados")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            ForEach([Severity.critical, .high, .medium, .low], id: \.self) { s in
                VStack(spacing: 2) {
                    Text("\(model.count(s))").font(.title2).bold().foregroundColor(model.count(s) > 0 ? s.color : .secondary)
                    Text(s.label).font(.caption).foregroundColor(.secondary)
                }
                .frame(minWidth: 54)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var filters: some View {
        HStack(spacing: 12) {
            Picker("Categoría", selection: $category) {
                Text("Todas las categorías").tag(FindingCategory?.none)
                Divider()
                ForEach(FindingCategory.allCases) { c in
                    Text(c.rawValue).tag(FindingCategory?.some(c))
                }
            }
            .frame(width: 280)
            Toggle("Mostrar todo (incluye lo que está bien)", isOn: $showOK).toggleStyle(.checkbox)
            Spacer()
            if !model.ignored.isEmpty {
                Text("\(model.ignored.count) ignorados").font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}

private struct FindingRow: View {
    let finding: Finding
    let onRemove: () -> Void
    let onIgnore: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: finding.severity.icon)
                .foregroundColor(finding.severity.color)
                .font(.system(size: 16))
                .frame(width: 20)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(finding.title).font(.body.weight(.medium)).lineLimit(1)
                    if finding.severity > .info {
                        Pill(text: finding.severity.label, color: finding.severity.color)
                    }
                }
                Text(finding.detail)
                    .font(.caption).foregroundColor(.secondary)
                    .lineLimit(3).truncationMode(.middle)
                ForEach(finding.reasons, id: \.self) { r in
                    Text("• " + r).font(.caption).foregroundColor(finding.severity >= .medium ? finding.severity.color : .secondary)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if let p = finding.path {
                    RevealButton(url: p)
                }
                if finding.severity >= .low {
                    if finding.action != nil {
                        Button("Eliminar", action: onRemove)
                            .help("Detener y mover a la Papelera")
                    }
                    Button("Ignorar", action: onIgnore)
                        .help("Lo reconozco: no volver a mostrarlo")
                }
            }
            .opacity(hover || finding.severity >= .medium ? 1 : 0.6)
        }
        .padding(.vertical, 4)
        .onHover { hover = $0 }
    }
}
