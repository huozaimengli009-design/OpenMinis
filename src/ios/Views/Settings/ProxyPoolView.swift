import SwiftUI
import WebKit
import UIKit

// MARK: - Adapter presets

struct ProxyAdapter: Identifiable, Hashable {
    let id: String
    let name: String
    let port: Int
    let priority: Int
    let installedByDefault: Bool
    let loginKind: String
    let loginGuide: String
    let panelPath: String
    let healthPath: String
    let overviewPaths: [String]
    let startCommand: String
    let stopCommand: String
    let quotaFields: [String]
    let checkinFields: [String]
    let expiryFields: [String]
    let fallbackNote: String

    var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }
    var panelURL: URL { URL(string: "http://127.0.0.1:\(port)\(panelPath)")! }
}

enum ProxyPoolCatalog {
    static let adapters: [ProxyAdapter] = [
        .init(id: "traework", name: "TraeWork", port: 7867, priority: 1, installedByDefault: true,
              loginKind: "子面板添加账号", loginGuide: "在 TraeWork 子面板添加账号；回调链接只粘回本机面板，不发聊天。",
              panelPath: "/panel/", healthPath: "/v1/models",
              overviewPaths: ["/panel/api/overview", "/api/overview", "/overview"],
              startCommand: "sh /var/minis/shared/start-all.sh",
              stopCommand: "pkill -f '[t]w2api' || true",
              quotaFields: ["points", "credit", "quota", "balance"],
              checkinFields: ["checked_in", "checkedIn", "checkin", "signed"],
              expiryFields: ["expire", "expiry", "expires_at", "valid_until"],
              fallbackNote: "快过期积分优先；403/503 进入冷却并切 WorkBuddy。"),
        .init(id: "workbuddy", name: "WorkBuddy", port: 8317, priority: 2, installedByDefault: true,
              loginKind: "微信扫码", loginGuide: "登录失效时在 Minis 终端运行网关 login 命令并扫码；凭证只留本机。",
              panelPath: "/", healthPath: "/v1/models",
              overviewPaths: ["/panel/api/overview", "/api/overview", "/overview", "/v1/usage"],
              startCommand: "sh /var/minis/shared/start-all.sh",
              stopCommand: "pkill -f '[w]orkbuddy-gateway' || true",
              quotaFields: ["quota", "credit", "points", "balance", "remaining"],
              checkinFields: ["checked_in", "checkedIn", "checkin", "signed"],
              expiryFields: ["expire", "expiry", "expires_at", "valid_until"],
              fallbackNote: "当前主力；无可用账号时切救援服务商。"),
        preset("minimax-code", "MiniMax Code", 7871, 3, "设备码", "启用后安装已审计网关，再用设备码登录。"),
        preset("qoder-cn", "Qoder CN", 7872, 4, "设备码", "启用后先核实免费额度，再安装网关并设备码登录。"),
        preset("codearts", "CodeArts", 7873, 5, "官方授权/回调", "启用后走官方授权；回调只粘回本机面板。"),
        preset("doubao-ark", "豆包官方 API", 7874, 6, "API Key", "优先火山方舟官方 API；Key 只填本机安全存储。"),
        preset("cline-opencodezen", "Cline / OpenCodeZen", 7875, 7, "账号/API Key", "免费池兜底；启用后按各自官方方式登录。"),
        preset("antigravity", "Antigravity", 7876, 8, "官方授权", "强模型手动专线；启用前核实地区与账号风险。"),
        preset("claude-code", "Claude Code", 7877, 9, "官方授权", "强模型手动专线；不用主号冒险测试。"),
        preset("codex", "Codex", 7878, 10, "官方授权", "强模型手动专线；启用后正常登录验收。"),
    ]

    private static func preset(_ id: String, _ name: String, _ port: Int, _ priority: Int,
                               _ loginKind: String, _ guide: String) -> ProxyAdapter {
        .init(id: id, name: name, port: port, priority: priority, installedByDefault: false,
              loginKind: loginKind, loginGuide: guide,
              panelPath: "/panel/", healthPath: "/v1/models",
              overviewPaths: ["/panel/api/overview", "/api/overview", "/overview"],
              startCommand: "sh /var/minis/shared/proxy-pool/\(id)/start.sh",
              stopCommand: "sh /var/minis/shared/proxy-pool/\(id)/stop.sh",
              quotaFields: ["quota", "points", "credit", "balance", "remaining"],
              checkinFields: ["checked_in", "checkedIn", "checkin", "signed"],
              expiryFields: ["expire", "expiry", "expires_at", "valid_until"],
              fallbackNote: "预设已写入，默认关闭；启用后才安装网关和登录账号。")
    }
}

// MARK: - Runtime

enum ProxyPoolRuntime {
    static let sessionId = "proxy-pool"

    static func runShell(_ command: String, timeout: TimeInterval = 90) async throws -> String {
        if !ISHKernel.shared.isBooted {
            try RootfsManager.shared.installIfNeeded()
            let err = ISHKernel.shared.boot(withRootPath: RootfsManager.shared.rootfsPath.path)
            if err < 0 { throw NSError(domain: "ProxyPool", code: Int(err),
                userInfo: [NSLocalizedDescriptionKey: "iSH 启动失败（\(err)）"]) }
            MinisFsRouter.shared.installHook()
            RootfsManager.shared.applyDefaultMountOverlay()
        }
        let result = try await ISHExecutionCoordinator.shared.execute(
            sessionId: sessionId, command: command, timeout: timeout,
            ownerId: sessionId, lineCallback: { _ in }, pidCallback: { _ in })
        let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.exitCode != 0 {
            throw NSError(domain: "ProxyPool", code: Int(result.exitCode),
                userInfo: [NSLocalizedDescriptionKey: output.isEmpty ? "命令失败（\(result.exitCode)）" : output])
        }
        return output
    }

    static func startAll() async throws -> String {
        try await runShell("sh /var/minis/shared/start-all.sh")
    }

    static func healthCheck() async throws -> String {
        let command = """
        echo '== 进程 =='; ps | grep -E 'workbuddy|tw2api|watchdog' | grep -v grep || true
        echo '== 端口 =='
        for p in 8317 7867; do wget -qO- -T 3 "http://127.0.0.1:$p/v1/models" >/dev/null 2>&1 && echo "$p 正常" || echo "$p 不通"; done
        echo '== 看门狗 =='; ps | grep '[w]atchdog' || echo '未发现'
        echo '== 日志 =='; du -h /var/minis/shared/logs/* 2>/dev/null | tail -10 || true
        echo '== 脚本 =='; ls -l /var/minis/shared/start-all.sh /var/minis/shared/watchdog.sh 2>/dev/null || true
        """
        return try await runShell(command, timeout: 45)
    }

    static func redact(_ text: String) -> String {
        var out = text
        let patterns = [
            #"(?i)(token|api[_-]?key|authorization|cookie|password|secret)\s*[:=]\s*\S+"#,
            #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
            #"https?://[^\s?]+\?[^\s]+"#,
            #"\b[A-Za-z0-9_-]{32,}\b"#,
        ]
        for pattern in patterns {
            out = out.replacingOccurrences(of: pattern, with: "[已遮蔽]", options: .regularExpression)
        }
        return out
    }
}

struct ProxyStatus {
    var online = false
    var detail = "未检查"
    var quota = "—"
    var checkin = "—"
    var expiry = "—"
    var httpCode: Int?
}

@MainActor
final class ProxyPoolViewModel: ObservableObject {
    @Published var statuses: [String: ProxyStatus] = [:]
    @Published var busy = false
    @Published var message = ""
    @Published var healthText = ""
    @Published var cooldownUntil: [String: Date] = [:]
    @Published var enabledPresets: Set<String> = Set(
        UserDefaults.standard.stringArray(forKey: "proxyPool.enabledPresets") ?? [])

    init() {
        for adapter in ProxyPoolCatalog.adapters {
            if let ts = UserDefaults.standard.object(forKey: "proxyPool.cooldown.\(adapter.id)") as? Date,
               ts > Date() { cooldownUntil[adapter.id] = ts }
        }
    }

    func isEnabled(_ adapter: ProxyAdapter) -> Bool {
        adapter.installedByDefault || enabledPresets.contains(adapter.id)
    }

    func setPreset(_ adapter: ProxyAdapter, enabled: Bool) {
        if enabled { enabledPresets.insert(adapter.id) } else { enabledPresets.remove(adapter.id) }
        UserDefaults.standard.set(Array(enabledPresets), forKey: "proxyPool.enabledPresets")
        message = enabled ? "\(adapter.name) 预设已启用，下一步安装网关并登录。" : "\(adapter.name) 已关闭。"
    }

    func refresh() async {
        busy = true; defer { busy = false }
        for adapter in ProxyPoolCatalog.adapters where adapter.installedByDefault {
            statuses[adapter.id] = await fetchStatus(adapter)
        }
        message = "状态已刷新"
    }

    func startAll() async {
        busy = true; defer { busy = false }
        do {
            _ = try await ProxyPoolRuntime.startAll()
            message = "启动命令已执行，正在刷新状态"
            for adapter in ProxyPoolCatalog.adapters where adapter.installedByDefault {
                statuses[adapter.id] = await fetchStatus(adapter)
            }
        } catch { message = "启动失败：\(error.localizedDescription)" }
    }

    func runAdapter(_ adapter: ProxyAdapter, command: String, label: String) async {
        busy = true; defer { busy = false }
        do {
            _ = try await ProxyPoolRuntime.runShell(command)
            message = "\(adapter.name) \(label)完成"
            if adapter.installedByDefault { statuses[adapter.id] = await fetchStatus(adapter) }
        } catch { message = "\(adapter.name) \(label)失败：\(error.localizedDescription)" }
    }

    func health() async {
        busy = true; defer { busy = false }
        do { healthText = ProxyPoolRuntime.redact(try await ProxyPoolRuntime.healthCheck()) }
        catch { healthText = "体检失败：\(error.localizedDescription)" }
    }

    func markCooldown(_ adapter: ProxyAdapter, minutes: Int = 30) {
        let until = Date().addingTimeInterval(TimeInterval(minutes * 60))
        cooldownUntil[adapter.id] = until
        UserDefaults.standard.set(until, forKey: "proxyPool.cooldown.\(adapter.id)")
    }

    func clearCooldown(_ adapter: ProxyAdapter) {
        cooldownUntil[adapter.id] = nil
        UserDefaults.standard.removeObject(forKey: "proxyPool.cooldown.\(adapter.id)")
    }

    private func fetchStatus(_ adapter: ProxyAdapter) async -> ProxyStatus {
        var status = ProxyStatus()
        let health = await request(adapter, path: adapter.healthPath)
        status.httpCode = health.code
        status.online = health.code == 200
        status.detail = health.code.map { "HTTP \($0)" } ?? "连接失败"
        if health.code == 403 || health.code == 503 { markCooldown(adapter) }

        for path in adapter.overviewPaths {
            let result = await request(adapter, path: path)
            guard result.code == 200, let data = result.data,
                  let object = try? JSONSerialization.jsonObject(with: data) else { continue }
            status.quota = Self.findValue(object, keys: adapter.quotaFields) ?? status.quota
            status.checkin = Self.findValue(object, keys: adapter.checkinFields) ?? status.checkin
            status.expiry = Self.findValue(object, keys: adapter.expiryFields) ?? status.expiry
            if status.quota != "—" || status.checkin != "—" { break }
        }
        return status
    }

    private func request(_ adapter: ProxyAdapter, path: String) async -> (code: Int?, data: Data?) {
        guard let url = URL(string: "http://127.0.0.1:\(adapter.port)\(path)") else { return (nil, nil) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        req.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            return ((response as? HTTPURLResponse)?.statusCode, data)
        } catch { return (nil, nil) }
    }

    private static func findValue(_ object: Any, keys: [String]) -> String? {
        if let dict = object as? [String: Any] {
            for (key, value) in dict {
                let lower = key.lowercased()
                if keys.contains(where: { lower.contains($0.lowercased()) }),
                   !(value is [String: Any]), !(value is [Any]) {
                    if let bool = value as? Bool { return bool ? "已签到" : "未签到" }
                    return "\(value)"
                }
            }
            for value in dict.values {
                if let found = findValue(value, keys: keys) { return found }
            }
        } else if let array = object as? [Any] {
            for value in array {
                if let found = findValue(value, keys: keys) { return found }
            }
        }
        return nil
    }
}

// MARK: - View (one-screen, large targets, presets folded)

struct ProxyPoolView: View {
    @StateObject private var vm = ProxyPoolViewModel()
    @State private var webAdapter: ProxyAdapter?
    @State private var showPresets = false
    @State private var showTaskOrder = false
    @State private var diagnosticURL: URL?

    var body: some View {
        List {
            Section {
                Button { Task { await vm.startAll() } } label: {
                    Label(vm.busy ? "处理中…" : "一键启动反代", systemImage: "bolt.fill")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.busy)

                HStack(spacing: 10) {
                    Button { Task { await vm.refresh() } } label: {
                        Label("刷新", systemImage: "arrow.clockwise").frame(maxWidth: .infinity, minHeight: 40)
                    }.buttonStyle(.bordered)
                    Button { Task { await vm.health() } } label: {
                        Label("体检", systemImage: "stethoscope").frame(maxWidth: .infinity, minHeight: 40)
                    }.buttonStyle(.bordered)
                    Button { showTaskOrder = true } label: {
                        Label("任务单", systemImage: "list.clipboard").frame(maxWidth: .infinity, minHeight: 40)
                    }.buttonStyle(.bordered)
                }.disabled(vm.busy)

                if !vm.message.isEmpty {
                    Text(vm.message).font(.footnote).foregroundStyle(.secondary)
                }
            } header: { Text("常用操作") }

            Section("已接入") {
                ForEach(ProxyPoolCatalog.adapters.filter(\.installedByDefault)) { adapter in
                    adapterCard(adapter)
                }
            }

            Section {
                DisclosureGroup(isExpanded: $showPresets) {
                    ForEach(ProxyPoolCatalog.adapters.filter { !$0.installedByDefault }) { adapter in
                        presetRow(adapter)
                    }
                } label: {
                    Label("其他平台预设（默认关闭）", systemImage: "square.stack.3d.up")
                        .font(.headline)
                }
            }

            Section("故障切换") {
                Text("顺序：TraeWork 快过期积分 → WorkBuddy → 豆包官方 API → 免费池 → 强模型手动专线 → DeepSeek 官方救援。")
                Text("403/503 不连撞：号池记录冷却倒计时；聊天里请使用模型分组故障转移，成员顺序按上面排。")
                    .foregroundStyle(.secondary)
                NavigationLink { ModelGroupsView() } label: {
                    Label("打开模型分组设置", systemImage: "arrow.triangle.branch")
                        .frame(minHeight: 40)
                }
            }

            if !vm.healthText.isEmpty {
                Section("体检结果") {
                    Text(vm.healthText).font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                    Button("导出诊断包（自动遮凭证）") { exportDiagnostic() }
                        .frame(minHeight: 40)
                    if let diagnosticURL {
                        ShareLink(item: diagnosticURL) { Label("分享诊断包", systemImage: "square.and.arrow.up") }
                    }
                }
            }
        }
        .navigationTitle("反代号池")
        .task { await vm.refresh() }
        .sheet(item: $webAdapter) { adapter in
            ProxyWebSheet(adapter: adapter)
        }
        .sheet(isPresented: $showTaskOrder) {
            ProxyTaskOrderView()
        }
    }

    @ViewBuilder
    private func adapterCard(_ adapter: ProxyAdapter) -> some View {
        let status = vm.statuses[adapter.id] ?? ProxyStatus()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle().fill(status.online ? Color.green : Color.orange).frame(width: 11, height: 11)
                Text(adapter.name).font(.headline)
                Spacer()
                Text("\(adapter.port) · \(status.detail)").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                metric("额度/积分", status.quota)
                metric("签到", status.checkin)
                metric("到期", status.expiry)
            }
            if let until = vm.cooldownUntil[adapter.id], until > Date() {
                HStack {
                    Label("冷却到 \(until.formatted(date: .omitted, time: .shortened))", systemImage: "timer")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("清除") { vm.clearCooldown(adapter) }
                }.font(.footnote)
            }
            HStack(spacing: 8) {
                Button("启动") { Task { await vm.runAdapter(adapter, command: adapter.startCommand, label: "启动") } }
                Button("重启") {
                    Task {
                        await vm.runAdapter(adapter, command: adapter.stopCommand + "; sleep 1; " + adapter.startCommand, label: "重启")
                    }
                }
                Button("登录") { webAdapter = adapter }
                Button("子面板") { webAdapter = adapter }
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 40)
            .disabled(vm.busy)
            Text(adapter.fallbackNote).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
    }

    @ViewBuilder
    private func presetRow(_ adapter: ProxyAdapter) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(adapter.name).font(.headline)
                    Text("端口 \(adapter.port) · \(adapter.loginKind) · 优先级 \(adapter.priority)")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { vm.isEnabled(adapter) },
                    set: { vm.setPreset(adapter, enabled: $0) }))
                    .labelsHidden()
            }
            if vm.isEnabled(adapter) {
                Text(adapter.loginGuide).font(.footnote).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button("登录入口") { webAdapter = adapter }
                    Button("子面板") { webAdapter = adapter }
                    Button("启动") {
                        Task { await vm.runAdapter(adapter, command: adapter.startCommand, label: "启动") }
                    }
                }.buttonStyle(.bordered).frame(minHeight: 40)
            }
        }
        .padding(.vertical, 3)
    }

    private func exportDiagnostic() {
        let statusLines = ProxyPoolCatalog.adapters.map { adapter in
            let s = vm.statuses[adapter.id]
            return "\(adapter.name) port=\(adapter.port) online=\(s?.online ?? false) http=\(s?.httpCode.map(String.init) ?? "-") quota=\(s?.quota ?? "-") checkin=\(s?.checkin ?? "-")"
        }.joined(separator: "\n")
        let text = ProxyPoolRuntime.redact("""
        Minis知行版反代诊断包
        时间：\(Date().formatted())
        \(statusLines)

        \(vm.healthText)
        """)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("proxy-pool-diagnostic.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        diagnosticURL = url
    }
}

private struct ProxyWebSheet: View {
    let adapter: ProxyAdapter
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(adapter.loginGuide)
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                ProxyWebView(url: adapter.panelURL)
            }
            .navigationTitle(adapter.name)
            .toolbar { Button("完成") { dismiss() } }
        }
    }
}

private struct ProxyWebView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.load(URLRequest(url: url))
        return view
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - Task order + cost guard

struct ProxyTaskOrderView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var maxTools = 8
    @State private var reportLimit = 400
    @State private var contextLimit = 120_000
    @State private var balanceText = ""

    private var estimatedTokens: Int { max(1, text.count / 2) }
    private var parsedTools: Int? { firstInt(after: ["最多", "上限", "工具"], in: text) }
    private var forbidden: [String] {
        text.split(separator: "\n").map(String.init)
            .filter { $0.contains("禁止") || $0.contains("不要") || $0.contains("不许") }
    }
    private var warnings: [String] {
        var result: [String] = []
        if estimatedTokens > contextLimit { result.append("上下文预计 \(estimatedTokens) token，超过护栏 \(contextLimit)，建议新开对话或压缩。") }
        if let balance = Double(balanceText), balance < 2 { result.append("余额低：禁止自动重试，失败先停。") }
        if let parsedTools, parsedTools > maxTools { result.append("任务单工具上限 \(parsedTools) 高于护栏 \(maxTools)。") }
        return result
    }
    private var guardedText: String {
        """
        【任务单护栏】最多 \(min(parsedTools ?? maxTools, maxTools)) 次工具；报告不超过 \(reportLimit) 字；403/503 立即停，不自动重试；禁止输出凭证。
        \(forbidden.isEmpty ? "" : "禁区：\n" + forbidden.joined(separator: "\n") + "\n")
        \(text)

        【验收报告】完成项 / 未完成项 / 证据 / 风险，各一行。
        """
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("粘贴任务单") {
                    TextEditor(text: $text).frame(minHeight: 150)
                    Text("预计上下文约 \(estimatedTokens) token").foregroundStyle(.secondary)
                }
                Section("护栏") {
                    Stepper("工具上限 \(maxTools)", value: $maxTools, in: 1...30)
                    Stepper("报告字数 \(reportLimit)", value: $reportLimit, in: 100...2000, step: 100)
                    Stepper("上下文上限 \(contextLimit)", value: $contextLimit, in: 20_000...500_000, step: 20_000)
                    TextField("当前余额（元，可空）", text: $balanceText).keyboardType(.decimalPad)
                }
                if !warnings.isEmpty {
                    Section("提醒") {
                        ForEach(warnings, id: \.self) {
                            Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                }
                Section("生成") {
                    Button("复制带护栏任务单") {
                        UIPasteboard.general.string = guardedText
                    }.frame(minHeight: 44)
                    Text(guardedText).font(.footnote).textSelection(.enabled)
                }
            }
            .navigationTitle("任务单模式")
            .toolbar { Button("完成") { dismiss() } }
        }
    }

    private func firstInt(after keywords: [String], in text: String) -> Int? {
        for line in text.split(separator: "\n") where keywords.contains(where: { line.contains($0) }) {
            if let match = line.range(of: #"\d+"#, options: .regularExpression) {
                return Int(line[match])
            }
        }
        return nil
    }
}
