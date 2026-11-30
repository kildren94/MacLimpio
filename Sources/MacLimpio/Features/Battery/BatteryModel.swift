import Foundation

struct BatteryInfo {
    var cycleCount: Int?
    var designCycles: Int?
    var maxCapacity: Int?        // mAh actuales a carga completa
    var designCapacity: Int?     // mAh de fábrica
    var percent: Int?
    var isCharging = false
    var externalConnected = false
    var fullyCharged = false
    var temperature: Double?     // °C
    var timeRemaining: Int?      // minutos
    var condition: String?
    var reportedHealth: Int?     // "Capacidad máxima" que informa macOS, si existe

    var health: Double? {
        if let h = reportedHealth { return Double(h) / 100 }
        guard let m = maxCapacity, let d = designCapacity, d > 0 else { return nil }
        return min(1.0, Double(m) / Double(d))
    }

    var conditionSpanish: String {
        switch condition?.lowercased() {
        case "normal"?, "good"?: return "Normal"
        case "replace soon"?: return "Reemplazar pronto"
        case "replace now"?: return "Reemplazar ahora"
        case "service battery"?, "service recommended"?, "check battery"?: return "Se recomienda servicio técnico"
        case nil: return "Desconocida"
        default: return condition ?? "Desconocida"
        }
    }

    var conditionIsGood: Bool { conditionSpanish == "Normal" }
}

enum BatteryEngine {
    static func read() -> BatteryInfo? {
        let r = Shell.run("/usr/sbin/ioreg", ["-rn", "AppleSmartBattery"], timeout: 10)
        guard r.output.contains("CycleCount") else { return nil }

        var values: [String: String] = [:]
        if let regex = try? NSRegularExpression(pattern: "^\\s*\"([A-Za-z0-9]+)\" = (.+)$", options: [.anchorsMatchLines]) {
            let ns = r.output as NSString
            for m in regex.matches(in: r.output, range: NSRange(location: 0, length: ns.length)) {
                values[ns.substring(with: m.range(at: 1))] = ns.substring(with: m.range(at: 2))
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        func int(_ k: String) -> Int? { values[k].flatMap { Int($0) } }
        func bool(_ k: String) -> Bool { values[k] == "Yes" }

        var b = BatteryInfo()
        b.cycleCount = int("CycleCount")
        b.designCycles = int("DesignCycleCount9C")
        b.designCapacity = int("DesignCapacity")
        // En Mac con Apple Silicon "MaxCapacity" es un porcentaje y los mAh están en "AppleRawMaxCapacity".
        let rawMax = int("AppleRawMaxCapacity")
        let maxCap = int("MaxCapacity")
        b.maxCapacity = rawMax ?? ((maxCap ?? 0) > 100 ? maxCap : nil)
        if let cur = int("CurrentCapacity"), let m = maxCap, m > 0 {
            b.percent = m <= 100 ? cur : Int((Double(cur) / Double(m) * 100).rounded())
        }
        b.isCharging = bool("IsCharging")
        b.externalConnected = bool("ExternalConnected")
        b.fullyCharged = bool("FullyCharged")
        if let t = int("Temperature") { b.temperature = Double(t) / 100 }
        if let t = int("TimeRemaining"), t > 0, t < 65535 { b.timeRemaining = t }

        // system_profiler añade la condición y, en macOS recientes, la capacidad máxima en %.
        let sp = Shell.run("/usr/sbin/system_profiler", ["SPPowerDataType"], timeout: 20).output
        for raw in sp.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Condition:") {
                b.condition = line.dropFirst("Condition:".count).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("Maximum Capacity:") {
                let v = line.dropFirst("Maximum Capacity:".count).trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: "%", with: "")
                b.reportedHealth = Int(v)
            } else if b.cycleCount == nil, line.hasPrefix("Cycle Count:") {
                b.cycleCount = Int(line.dropFirst("Cycle Count:".count).trimmingCharacters(in: .whitespaces))
            }
        }
        return b
    }
}

@MainActor
final class BatteryModel: ObservableObject {
    @Published var info: BatteryInfo?
    @Published var isLoading = false
    @Published var loaded = false

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        info = await Task.detached(priority: .userInitiated) { BatteryEngine.read() }.value
        isLoading = false
        loaded = true
    }
}
