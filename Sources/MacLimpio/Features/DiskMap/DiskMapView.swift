import SwiftUI

struct DiskMapView: View {
    @ObservedObject var model: DiskMapModel
    @State private var confirmTrash: DiskNode?

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Mapa del disco",
                          subtitle: "Descubre qué carpetas ocupan más espacio. Haz clic en un anillo para entrar.",
                          icon: "chart.pie", tint: .appIndigo) {
                if model.isScanning {
                    Button("Detener") { model.cancel() }
                } else {
                    Menu {
                        ForEach(DiskMapModel.Scope.allCases) { s in
                            Button(s.rawValue) { model.start(s) }
                        }
                    } label: {
                        Label(model.root == nil ? "Analizar" : "Analizar de nuevo", systemImage: "magnifyingglass")
                    }
                    .frame(width: 170)
                }
            }

            if let msg = model.message {
                HStack {
                    Image(systemName: "info.circle.fill").foregroundColor(.appIndigo)
                    Text(msg).font(.callout)
                    Spacer()
                    Button { model.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.appIndigo.opacity(0.08)))
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            Divider()

            if model.isScanning {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("\(Fmt.count(model.scannedFiles)) archivos analizados").font(.callout).monoDigits()
                    Text(model.currentPath).font(.caption).foregroundColor(.secondary)
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 500)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let current = model.current {
                breadcrumbs(current)
                Divider()
                HSplitView {
                    SunburstView(model: model, current: current)
                        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                        .padding(16)
                    childList(current)
                        .frame(minWidth: 320, idealWidth: 380, maxWidth: 520)
                }
            } else {
                EmptyStateView(icon: "chart.pie",
                               title: "¿Dónde se fue tu espacio?",
                               message: "Analiza tu carpeta personal (rápido), el disco completo o una carpeta concreta. Verás un mapa interactivo con lo que más ocupa.")
            }
        }
        .alert(item: $confirmTrash) { node in
            Alert(title: Text("¿Mover «\(node.name)» a la Papelera?"),
                  message: Text("Ocupa \(Fmt.bytes(node.size)). Podrás recuperarlo desde la Papelera."),
                  primaryButton: .destructive(Text("Mover a la Papelera")) { model.trash(node) },
                  secondaryButton: .cancel(Text("Cancelar")))
        }
    }

    private func breadcrumbs(_ current: DiskNode) -> some View {
        HStack(spacing: 4) {
            Button {
                model.goUp()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(current.parent == nil)
            .help("Subir un nivel")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(current.path) { n in
                        Button(n.name) { model.open(n) }
                            .buttonStyle(.borderless)
                            .foregroundColor(n === current ? .primary : .accentColor)
                        if n !== current {
                            Image(systemName: "chevron.right").font(.caption2).foregroundColor(.secondary)
                        }
                    }
                }
            }
            Spacer()
            Text(Fmt.bytes(current.size)).font(.headline).monoDigits()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func childList(_ current: DiskNode) -> some View {
        VStack(spacing: 0) {
            List {
                ForEach(current.children) { n in
                    DiskNodeRow(node: n, parentSize: current.size,
                                isSelected: model.selected === n || model.hovered === n)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { model.open(n) }
                        .onTapGesture { model.selected = n }
                        .contextMenu {
                            if n.canOpen { Button("Abrir") { model.open(n) } }
                            if !n.isAggregate {
                                Button("Mostrar en el Finder") { FS.reveal([n.url]) }
                                if model.canTrash(n) {
                                    Divider()
                                    Button("Mover a la Papelera…") { confirmTrash = n }
                                }
                            }
                        }
                }
            }
            .insetList(alternating: false)

            ActionBar {
                if let s = model.selected, !s.isAggregate {
                    Text(s.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button { FS.reveal([s.url]) } label: { Image(systemName: "magnifyingglass") }
                        .help("Mostrar en el Finder")
                    Button("Mover a la Papelera") { confirmTrash = s }
                        .disabled(!model.canTrash(s))
                        .help(model.canTrash(s) ? "" : "Carpeta del sistema o de tu usuario: no se puede borrar desde aquí")
                } else {
                    Text("Doble clic para entrar en una carpeta · clic derecho para más opciones")
                        .font(.caption).foregroundColor(.secondary)
                    Spacer()
                }
            }
        }
    }
}

private struct DiskNodeRow: View {
    let node: DiskNode
    let parentSize: Int64
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            if node.isAggregate {
                Image(systemName: "ellipsis.circle").frame(width: 18).foregroundColor(.secondary)
            } else {
                FileIcon(url: node.url, size: 18)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(node.name).lineLimit(1).truncationMode(.middle)
                    .foregroundColor(node.isAggregate ? .secondary : .primary)
                UsageBar(fraction: parentSize > 0 ? Double(node.size) / Double(parentSize) : 0, height: 4)
            }
            Text(Fmt.bytes(node.size)).font(.callout).monoDigits().foregroundColor(.secondary)
                .frame(width: 76, alignment: .trailing)
            if node.canOpen {
                Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.accentColor.opacity(0.15) : .clear))
    }
}

// MARK: - Gráfico de anillos

struct ArcShape: Shape {
    let start: Double
    let end: Double
    let inner: CGFloat
    let outer: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let a0 = Angle(radians: start * 2 * .pi - .pi / 2)
        let a1 = Angle(radians: end * 2 * .pi - .pi / 2)
        var p = Path()
        p.addArc(center: c, radius: outer, startAngle: a0, endAngle: a1, clockwise: false)
        p.addArc(center: c, radius: inner, startAngle: a1, endAngle: a0, clockwise: true)
        p.closeSubpath()
        return p
    }
}

private struct SunburstView: View {
    @ObservedObject var model: DiskMapModel
    let current: DiskNode

    private static let hues: [Double] = [0.58, 0.08, 0.38, 0.92, 0.13, 0.70, 0.48, 0.02, 0.27, 0.80]

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let center = side * 0.17
            let ring = (side / 2 - center - 4) / CGFloat(DiskMapModel.maxDepth)
            let segments = model.segments()
            ZStack {
                ForEach(segments) { seg in
                    let inner = center + ring * CGFloat(seg.depth - 1) + 1
                    let shape = ArcShape(start: seg.start, end: seg.end, inner: inner, outer: inner + ring - 1)
                    shape
                        .fill(color(for: seg))
                        .overlay(shape.stroke(Color(NSColor.windowBackgroundColor), lineWidth: 0.8))
                        .opacity(model.hovered == nil || model.hovered === seg.node ? 1 : 0.75)
                        .onHover { inside in
                            if inside { model.hovered = seg.node } else if model.hovered === seg.node { model.hovered = nil }
                        }
                        .onTapGesture { model.open(seg.node) }
                }
                centerLabel
                    .frame(width: center * 2 - 6, height: center * 2 - 6)
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    private var centerLabel: some View {
        let shown = model.hovered ?? current
        return ZStack {
            Circle().fill(Color(NSColor.controlBackgroundColor))
            Circle().stroke(Color.secondary.opacity(0.2))
            VStack(spacing: 2) {
                Text(shown.name)
                    .font(.caption).bold()
                    .lineLimit(2).multilineTextAlignment(.center)
                Text(Fmt.bytes(shown.size)).font(.callout).monoDigits()
                if model.hovered == nil && current.parent != nil {
                    Text("Clic para subir").font(.caption2).foregroundColor(.secondary)
                }
            }
            .padding(8)
        }
        .contentShape(Circle())
        .onTapGesture { model.goUp() }
    }

    private func color(for seg: RingSegment) -> Color {
        if seg.node.isAggregate { return Color.gray.opacity(0.35) }
        let hue = Self.hues[seg.colorIndex % Self.hues.count]
        let sat = max(0.25, 0.62 - Double(seg.depth - 1) * 0.1)
        let bri = min(0.98, 0.82 + Double(seg.depth - 1) * 0.04)
        return Color(hue: hue, saturation: seg.node.isDirectory ? sat : sat * 0.6, brightness: bri)
    }
}
