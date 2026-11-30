import SwiftUI

struct BatteryView: View {
    @ObservedObject var model: BatteryModel

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: "Batería",
                          subtitle: "Salud, ciclos de carga y estado actual de la batería.",
                          icon: "battery.100", tint: .green) {
                Button {
                    Task { await model.load() }
                } label: {
                    Label("Actualizar", systemImage: "arrow.clockwise")
                }
                .disabled(model.isLoading)
            }
            Divider()

            if model.isLoading && !model.loaded {
                ScanningView(text: "Leyendo la información de la batería…")
            } else if let b = model.info {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack(alignment: .center, spacing: 28) {
                            HealthRing(health: b.health)
                                .frame(width: 170, height: 170)
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Condición: \(b.conditionSpanish)")
                                    .font(.title3).bold()
                                    .foregroundColor(b.conditionIsGood ? .primary : .orange)
                                Text(healthText(b)).foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], spacing: 14) {
                            stat("Ciclos de carga",
                                 b.cycleCount.map { "\($0)" } ?? "—",
                                 b.designCycles.map { "de \($0) previstos por Apple" } ?? "Apple prevé ~1000 en Mac portátiles")
                            stat("Capacidad actual",
                                 b.maxCapacity.map { "\($0) mAh" } ?? "—",
                                 b.designCapacity.map { "Original: \($0) mAh" } ?? "")
                            stat("Carga", b.percent.map { "\($0) %" } ?? "—", chargeText(b))
                            stat("Temperatura",
                                 b.temperature.map { String(format: "%.1f °C", $0) } ?? "—",
                                 (b.temperature ?? 0) > 40 ? "Alta: evita usarlo sobre la cama o cojines" : "Normal")
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Consejos para alargar su vida").font(.headline)
                            tip("Evita dejarlo enchufado al 100 % todo el día si lo usas siempre conectado; desconéctalo de vez en cuando.")
                            tip("El calor es lo que más la desgasta: no lo cargues dentro de una funda ni sobre superficies blandas.")
                            tip("Revisa la sección Procesos: una app que consume CPU sin parar también agota la batería.")
                            tip("Si la condición dice «Se recomienda servicio técnico», la batería ya no retiene bien la carga y conviene cambiarla.")
                        }
                    }
                    .padding(24)
                }
            } else {
                EmptyStateView(icon: "powerplug",
                               title: "Este Mac no tiene batería",
                               message: "No se encontró información de batería (por ejemplo, en un iMac o Mac mini).")
            }
        }
        .task { if !model.loaded { await model.load() } }
    }

    private func healthText(_ b: BatteryInfo) -> String {
        guard let h = b.health else { return "macOS no informa la capacidad máxima de esta batería." }
        let pct = Int((h * 100).rounded())
        if pct >= 85 { return "La batería conserva el \(pct) % de su capacidad original. Está en buen estado." }
        if pct >= 75 { return "Conserva el \(pct) % de su capacidad original. Desgaste normal para su edad; durará algo menos que cuando era nueva." }
        return "Conserva solo el \(pct) % de su capacidad original. Si la autonomía ya no te alcanza, considera reemplazarla."
    }

    private func chargeText(_ b: BatteryInfo) -> String {
        if b.fullyCharged { return "Carga completa" }
        if b.isCharging { return b.timeRemaining.map { "Cargando · lista en \(minutes($0))" } ?? "Cargando" }
        if b.externalConnected { return "Conectado, sin cargar" }
        return b.timeRemaining.map { "Con batería · quedan \(minutes($0))" } ?? "Con batería"
    }

    private func minutes(_ m: Int) -> String {
        m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }

    private func stat(_ title: String, _ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(caption).font(.caption).foregroundColor(.secondary).lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.secondary.opacity(0.15)))
    }

    private func tip(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lightbulb").foregroundColor(.yellow)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct HealthRing: View {
    let health: Double?

    private var color: Color {
        guard let h = health else { return .gray }
        return h >= 0.85 ? .green : (h >= 0.75 ? .orange : .red)
    }

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 16)
            Circle()
                .trim(from: 0, to: CGFloat(health ?? 0))
                .stroke(color, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(health.map { "\(Int(($0 * 100).rounded())) %" } ?? "—")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                Text("de salud").font(.caption).foregroundColor(.secondary)
            }
        }
    }
}
