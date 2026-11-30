import SwiftUI
import AppKit

// Equivalentes compatibles con macOS 11 Big Sur de funciones de SwiftUI que llegaron en macOS 12.

extension Color {
    static let appTeal = Color(red: 0.19, green: 0.69, blue: 0.78)
    static let appIndigo = Color(red: 0.35, green: 0.34, blue: 0.84)
    static let appCyan = Color(red: 0.20, green: 0.68, blue: 0.90)
    static let appBrown = Color(red: 0.64, green: 0.52, blue: 0.37)
}

extension View {
    /// Números de ancho fijo (macOS 12+); en Big Sur se muestran normales.
    @ViewBuilder
    func monoDigits() -> some View {
        if #available(macOS 12.0, *) {
            self.monospacedDigit()
        } else {
            self
        }
    }

    /// Lista con estilo «inset»; las filas alternadas solo existen desde macOS 12.
    @ViewBuilder
    func insetList(alternating: Bool = false) -> some View {
        if #available(macOS 12.0, *) {
            self.listStyle(.inset(alternatesRowBackgrounds: alternating))
        } else {
            self.listStyle(InsetListStyle())
        }
    }

    /// Botón de acción principal, relleno de color (equivale a .borderedProminent + .tint).
    func prominentButton(_ color: Color = .accentColor) -> some View {
        buttonStyle(ProminentButtonStyle(color: color))
    }

    /// Ejecuta una tarea asíncrona al aparecer la vista (equivale a .task de macOS 12).
    func taskCompat(_ action: @escaping () async -> Void) -> some View {
        onAppear { Task { await action() } }
    }
}

struct ProminentButtonStyle: ButtonStyle {
    var color: Color

    func makeBody(configuration: Configuration) -> some View {
        ProminentBody(configuration: configuration, color: color)
    }

    private struct ProminentBody: View {
        let configuration: ButtonStyleConfiguration
        let color: Color
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(color.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.35))
                )
                .contentShape(Rectangle())
        }
    }
}
