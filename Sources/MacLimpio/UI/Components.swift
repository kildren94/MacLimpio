import SwiftUI
import AppKit

/// Encabezado común de cada sección.
struct SectionHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.15))
                    .frame(width: 48, height: 48)
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(tint)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2).bold()
                Text(subtitle).font(.callout).foregroundColor(.secondary)
            }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }
}

/// Barra inferior con resumen y botón de acción.
struct ActionBar<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) { content() }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color(NSColor.windowBackgroundColor))
        }
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundColor(.secondary)
            Text(title).font(.title3).bold()
            Text(message)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

struct ScanningView: View {
    let text: String
    var progress: Double? = nil
    var body: some View {
        VStack(spacing: 14) {
            if let p = progress {
                ProgressView(value: p).frame(width: 280)
            } else {
                ProgressView()
            }
            Text(text).font(.callout).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Ícono real de un archivo o app (desde el Finder).
struct FileIcon: View {
    let url: URL
    var size: CGFloat = 20
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

struct RevealButton: View {
    let url: URL
    var body: some View {
        Button {
            FS.reveal([url])
        } label: {
            Image(systemName: "magnifyingglass")
        }
        .buttonStyle(.borderless)
        .help("Mostrar en el Finder")
    }
}

struct Pill: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundColor(color)
    }
}

/// Aviso cuando la app no tiene Acceso total al disco.
struct FullDiskAccessBanner: View {
    @State private var granted = Permissions.hasFullDiskAccess
    var body: some View {
        if !granted {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield").foregroundColor(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recomendado: dale «Acceso total al disco» a MacLimpio").font(.callout).bold()
                    Text("Sin ese permiso macOS oculta algunas carpetas y los análisis quedan incompletos.")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("Abrir Ajustes") { Permissions.openFullDiskAccessSettings() }
                Button("Revisar de nuevo") { granted = Permissions.hasFullDiskAccess }
                    .buttonStyle(.borderless)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.10)))
            .padding(.horizontal, 20)
        }
    }
}
