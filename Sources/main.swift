import SwiftUI

// MARK: - Model

struct AirPods: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let icon: String
    let connected: Bool
    let left: Int?
    let right: Int?
    let caseLevel: Int?
    let single: Int?   // AirPods Max / single-battery headphones
    var leftCharging = false
    var rightCharging = false
    var caseCharging = false
    var singleCharging = false

    var lowest: Int? { [left, right, single].compactMap { $0 }.min() }
}

// MARK: - Reader

enum AirPodsReader {
    static func read() -> [AirPods] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["SPBluetoothDataType"] as? [[String: Any]] else { return [] }

        let power = PowerSources.read()
        var result: [AirPods] = []
        for item in items {
            for (key, connected) in [("device_connected", true), ("device_not_connected", false)] {
                guard let list = item[key] as? [[String: Any]] else { continue }
                for entry in list {
                    for (name, value) in entry {
                        guard let props = value as? [String: Any] else { continue }
                        let left = level(props["device_batteryLevelLeft"])
                        let right = level(props["device_batteryLevelRight"])
                        let caseLevel = level(props["device_batteryLevelCase"])
                        let single = level(props["device_batteryLevelMain"])
                        let isAudio = name.lowercased().contains("airpods")
                            || name.lowercased().contains("beats")
                            || (props["device_minorType"] as? String)?.lowercased().contains("head") == true
                        guard isAudio, [left, right, caseLevel, single].contains(where: { $0 != nil }) else { continue }
                        var pods = AirPods(name: name, icon: icon(for: name), connected: connected,
                                           left: left, right: right, caseLevel: caseLevel, single: single)
                        PowerSources.applyCharging(power, to: &pods)
                        result.append(pods)
                    }
                }
            }
        }
        return result.sorted { ($0.connected ? 0 : 1, $0.name) < ($1.connected ? 0 : 1, $1.name) }
    }

    private static func level(_ v: Any?) -> Int? {
        guard let s = v as? String else { return nil }
        return Int(s.filter(\.isNumber))
    }

    private static func icon(for name: String) -> String {
        let n = name.lowercased()
        if n.contains("max") { return "airpodsmax" }
        if n.contains("pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        return "headphones"
    }
}

/// Charging state from `pmset -g accps`. system_profiler has levels but no charging flag.
/// pmset names devices differently (e.g. "Guilherme’s AirPods 2" + "… Case"), so entries
/// are matched to system_profiler devices by battery levels.
enum PowerSources {
    struct Entry { let name: String; let level: Int; let charging: Bool }
    struct Group { var buds: [Entry] = []; var caseEntry: Entry? }

    static func read() -> [Group] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["-g", "accps"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let out = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .macOSRoman) ?? ""

        // Line format: " -Name (id=123)\t34%; charging; 0:00 remaining present: true"
        let regex = #/^\s*-(.+?)\s+\(id=\d+\)\s+(\d+)%;\s*([^;]*)/#
        var groups: [String: Group] = [:]
        for line in out.split(separator: "\n") {
            guard let m = String(line).firstMatch(of: regex), let lvl = Int(m.2) else { continue }
            let name = String(m.1)
            let state = m.3.trimmingCharacters(in: .whitespaces).lowercased()
            let entry = Entry(name: name, level: lvl, charging: state == "charging" || state == "finishing charge")
            if name.hasSuffix(" Case") {
                groups[String(name.dropLast(5)), default: Group()].caseEntry = entry
            } else {
                groups[name, default: Group()].buds.append(entry)
            }
        }
        return Array(groups.values)
    }

    static func applyCharging(_ groups: [Group], to pods: inout AirPods) {
        func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        func close(_ a: Int?, _ b: Int?) -> Bool {
            guard let a, let b else { return a == nil && b == nil }
            return abs(a - b) <= 3
        }
        let groupName: (Group) -> String = { norm($0.buds.first?.name ?? $0.caseEntry?.name ?? "") }

        if let single = pods.single {
            let singles = groups.filter { $0.buds.count == 1 && $0.caseEntry == nil }
            let name = norm(pods.name)
            if let e = (singles.first { groupName($0) == name }
                        ?? singles.first { close($0.buds[0].level, single) })?.buds.first {
                pods.singleCharging = e.charging
            }
            return
        }
        let budLevels = [pods.left, pods.right].compactMap { $0 }.sorted()
        let caseLevel = pods.caseLevel
        let byLevels: (Group) -> Bool = { g in
            let lv = g.buds.map(\.level).sorted()
            return lv.count == budLevels.count && zip(lv, budLevels).allSatisfy { close($0, $1) }
                && (caseLevel == nil || close(g.caseEntry?.level, caseLevel))
        }
        let name = norm(pods.name)
        guard let g = groups.first(where: { groupName($0) == name })
                ?? groups.first(where: byLevels) else { return }

        pods.caseCharging = g.caseEntry?.charging ?? false
        // pmset doesn't say which bud is left/right; apply to both if they agree, else match by closest level.
        if g.buds.allSatisfy({ $0.charging == g.buds.first?.charging }) {
            let c = g.buds.first?.charging ?? false
            pods.leftCharging = c && pods.left != nil
            pods.rightCharging = c && pods.right != nil
        } else if let l = pods.left, let r = pods.right {
            for b in g.buds {
                if abs(b.level - l) < abs(b.level - r) { pods.leftCharging = b.charging }
                else if abs(b.level - r) < abs(b.level - l) { pods.rightCharging = b.charging }
            }
        }
    }
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
    @Published var pods: [AirPods] = []
    @Published var lastUpdate = Date()
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        Task.detached {
            let result = AirPodsReader.read()
            await MainActor.run {
                self.pods = result
                self.lastUpdate = Date()
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// MARK: - UI

struct LevelGauge: View {
    let label: String
    let symbol: String
    let level: Int?
    var charging = false

    var color: Color { (level ?? 0) <= 20 ? .red : (level ?? 0) <= 40 ? .orange : .green }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 5)
                if let level {
                    Circle().trim(from: 0, to: CGFloat(level) / 100)
                        .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Image(systemName: symbol).font(.system(size: 18))
            }
            .frame(width: 54, height: 54)
            .overlay(alignment: .topTrailing) {
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(.green, in: Circle())
                        .offset(x: 4, y: -4)
                        .help("Charging")
                }
            }
            Text(level.map { "\($0)%" } ?? "—").monospacedDigit().font(.callout.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct AirPodsCard: View {
    let pods: AirPods

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: pods.icon)
                Text(pods.name).font(.headline).lineLimit(1)
                Spacer()
                Text(pods.connected ? "Connected" : "Last known")
                    .font(.caption2)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(pods.connected ? Color.green.opacity(0.2) : Color.gray.opacity(0.2),
                                in: Capsule())
            }
            HStack {
                if let single = pods.single {
                    LevelGauge(label: "Battery", symbol: pods.icon, level: single, charging: pods.singleCharging)
                } else {
                    LevelGauge(label: "Left", symbol: "airpod.left", level: pods.left, charging: pods.leftCharging)
                    LevelGauge(label: "Right", symbol: "airpod.right", level: pods.right, charging: pods.rightCharging)
                    LevelGauge(label: "Case", symbol: "airpods.chargingcase", level: pods.caseLevel,
                               charging: pods.caseCharging)
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .opacity(pods.connected ? 1 : 0.6)
    }
}

struct ContentView: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.pods.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "airpods").font(.largeTitle)
                    Text("No AirPods found").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding()
            }
            ForEach(store.pods) { AirPodsCard(pods: $0) }
            HStack {
                Text("Updated \(store.lastUpdate.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Refresh") { store.refresh() }
            }
        }
        .padding()
        .frame(width: 320)
    }
}

struct AirPodsBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store()
    var body: some Scene {
        Window("airbat", id: "main") {
            ContentView(store: store)
        }
        .windowResizability(.contentSize)
    }
}

AirPodsBarApp.main()
