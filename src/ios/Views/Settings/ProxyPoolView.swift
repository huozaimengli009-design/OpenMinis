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
    let fallbackNote: String

    func baseURL(port override: Int? = nil) -> URL { URL(string: "http://127.0.0.1:\(override ?? port)")! }
    func panelURL(port override: Int? = nil) -> URL { URL(string: "http://127.0.0.1:\(override ?? port)\(panelPath)")! }
}

enum ProxyPoolCatalog {
    static let adapters: [ProxyAdapter] = [
        .init(id: "traework", name: "TraeWork", port: 7867, priority: 1, installedByDefault: true,
              loginKind: "子面板添加账号", loginGuide: "在 TraeWork 子面板添加账号；回调链接只粘回本机面板，不发聊天。",
              panelPath: "/panel/", healthPath: "/v1/models",
              overviewPaths: ["/panel/api/overview", "/api/overview", "/overview"],
              startCommand: "sh /var/minis/shared/start-all.sh",
              stopCommand: "pkill -f '[t]w2api' || true",
              fallbackNote: "快过期积分优先；403/503 进入冷却并切 WorkBuddy。"),
        .init(id: "workbuddy", name: "WorkBuddy", port: 8317, priority: 2, installedByDefault: true,
              loginKind: "微信扫码", loginGuide: "登录失效时在 Minis 终端运行网关 login 命令并扫码；凭证只留本机。",
              panelPath: "/", healthPath: "/v1/models",
              overviewPaths: ["/panel/api/overview", "/api/overview", "/overview", "/api/quota", "/api/usage", "/v1/usage"],
              startCommand: "sh /var/minis/shared/start-all.sh",
              stopCommand: "pkill -f '[w]orkbuddy-gateway' || true",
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

    static let scriptVersion = "proxy-pool-v3.3-20261229"

    // The app owns these scripts. Older phone scripts only checked whether a
    // process existed, so a fake-alive gateway (process present, port dead)
    // was never restarted. Every start/health run reinstalls this version.
    private static let managerScript = #"""
#!/bin/sh
# __VERSION__
BASE=/var/minis/shared
STATE="$BASE/proxy-pool-state"
LOGDIR="$BASE/logs"
mkdir -p "$STATE" "$LOGDIR"
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOGDIR/proxy-pool.log"; }
reason() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" > "$STATE/last-restart.txt"; log "$*"; }
probe() { wget -qO- -T 3 "http://127.0.0.1:$1/v1/models" >/dev/null 2>&1; }
main_pid() {
  # Bracketed rows are zombies. Remaining rows include iSH threads; the
  # lowest PID is the main process we launched/adopted.
  ps 2>/dev/null | grep "$1" | grep -v grep | grep -v '\[' | awk '{print $1}' | sort -n | head -1
}
kill_main() {
  pid=$(main_pid "$1")
  [ -n "$pid" ] || return 0
  reason "$2: kill fake/old main pid=$pid"
  kill "$pid" 2>/dev/null || true
  i=0; while [ $i -lt 5 ] && kill -0 "$pid" 2>/dev/null; do sleep 1; i=$((i+1)); done
  kill -9 "$pid" 2>/dev/null || true
  sleep 1
}
saved_port() { cat "$STATE/$1.port" 2>/dev/null || echo "$2"; }
save_port() { echo "$2" > "$STATE/$1.port"; }
trim_logs() {
  for f in "$LOGDIR"/*.log; do
    [ -f "$f" ] || continue
    size=$(wc -c < "$f" 2>/dev/null || echo 0)
    if [ "$size" -gt 524288 ]; then tail -c 262144 "$f" > "$f.tmp" && mv "$f.tmp" "$f"; fi
  done
}
start_trae() {
  port=$1
  cfg="$BASE/traework/config.json"
  if [ -f "$cfg" ]; then
    cp "$cfg" "$cfg.bak-proxy-pool" 2>/dev/null || true
    sed -i "s/127\.0\.0\.1:[0-9][0-9]*/127.0.0.1:$port/" "$cfg" 2>/dev/null || true
  fi
  (cd "$BASE/traework" && setsid ./tw2api -config "$cfg" >> "$LOGDIR/tw2api.log" 2>&1 < /dev/null &)
  echo $! > "$STATE/traework.pid"
}
start_wb() {
  port=$1
  (cd "$BASE/wb" && setsid ./workbuddy-gateway-linux-arm64 serve -webui -addr 127.0.0.1 -port "$port" -auth workbuddy.json >> "$LOGDIR/workbuddy.log" 2>&1 < /dev/null &)
  echo $! > "$STATE/workbuddy.pid"
}
ensure() {
  name=$1; pattern=$2; fallback=$3; candidates=$4
  port=$(saved_port "$name" "$fallback")
  if probe "$port"; then save_port "$name" "$port"; echo "$name ok port=$port"; return 0; fi
  pid=$(main_pid "$pattern")
  if [ -n "$pid" ]; then reason "$name fake-alive port=$port pid=$pid; restarting"; else reason "$name down port=$port; starting"; fi
  kill_main "$pattern" "$name"
  # Try current port first, then migrate if a zombie still owns it.
  for p in $port $candidates; do
    [ "$p" = "$port" ] || reason "$name migrate port $port->$p (old port unavailable); update provider address to 127.0.0.1:$p"
    if [ "$name" = traework ]; then start_trae "$p"; else start_wb "$p"; fi
    i=0; while [ $i -lt 12 ]; do probe "$p" && { save_port "$name" "$p"; log "$name recovered port=$p"; echo "$name ok port=$p"; return 0; }; sleep 1; i=$((i+1)); done
    kill_main "$pattern" "$name failed-bind-$p"
  done
  reason "$name FAILED all candidate ports: $port $candidates"
  echo "$name failed port=$port"; return 1
}
ensure_all() {
  # Serialize manual start and watchdog so repeated taps cannot stack gateways.
  lock="$STATE/ensure.lock"
  if ! mkdir "$lock" 2>/dev/null; then
    age=$(( $(date +%s) - $(stat -c %Y "$lock" 2>/dev/null || echo 0) ))
    [ "$age" -lt 180 ] && { log "ensure skipped: another run active"; return 0; }
    rmdir "$lock" 2>/dev/null || true; mkdir "$lock" 2>/dev/null || return 0
  fi
  trap 'rmdir "$STATE/ensure.lock" 2>/dev/null || true' EXIT INT TERM
  trim_logs
  ensure traework '[t]w2api' 7867 '7868 7869 7870'; a=$?
  ensure workbuddy '[w]orkbuddy-gateway' 8317 '8318 8319 8320'; b=$?
  rmdir "$lock" 2>/dev/null || true; trap - EXIT INT TERM
  [ $a -eq 0 ] && [ $b -eq 0 ]
}
watchdog() {
  if [ -f "$STATE/watchdog.pid" ] && kill -0 "$(cat "$STATE/watchdog.pid")" 2>/dev/null; then return 0; fi
  # Replace the old phone watchdog (process-exists-only logic) once.
  for pid in $(ps 2>/dev/null | grep '[w]atchdog.sh' | awk '{print $1}'); do kill "$pid" 2>/dev/null || true; done
  ( log "watchdog started version=__VERSION__";
    while true; do ensure_all >/dev/null 2>&1 || true; sleep 30; done ) >/dev/null 2>&1 &
  echo $! > "$STATE/watchdog.pid"
}
case "$1" in
  ensure) ensure_all ;;
  watchdog) watchdog ;;
  ports) echo "traework=$(saved_port traework 7867)"; echo "workbuddy=$(saved_port workbuddy 8317)" ;;
  *) ensure_all ;;
esac
"""#

    static func installScripts() async throws {
        let manager = managerScript.replacingOccurrences(of: "__VERSION__", with: scriptVersion)
        let command = """
        mkdir -p /var/minis/shared/logs /var/minis/shared/proxy-pool-state
        cat > /var/minis/shared/proxy-pool-manager.sh <<'EOS'
        \(manager)
        EOS
        cat > /var/minis/shared/start-all.sh <<'EOS'
        #!/bin/sh
        # \(scriptVersion)
        sh /var/minis/shared/proxy-pool-manager.sh ensure
        sh /var/minis/shared/proxy-pool-manager.sh watchdog
        EOS
        cat > /var/minis/shared/watchdog.sh <<'EOS'
        #!/bin/sh
        # \(scriptVersion)
        exec sh /var/minis/shared/proxy-pool-manager.sh watchdog
        EOS
        chmod +x /var/minis/shared/proxy-pool-manager.sh /var/minis/shared/start-all.sh /var/minis/shared/watchdog.sh
        echo installed-\(scriptVersion)
        """
        _ = try await runShell(command, timeout: 30)
    }

    static func startAll() async throws -> String {
        try await installScripts()
        return try await runShell("sh /var/minis/shared/start-all.sh", timeout: 120)
    }

    static func restart(adapterId: String) async throws -> String {
        try await installScripts()
        let pattern = adapterId == "traework" ? "[t]w2api" : "[w]orkbuddy-gateway"
        // Kill only the real main process (never bracketed zombies), then let
        // ensure() verify the port and migrate if the old port stays occupied.
        let command = """
        pid=$(ps 2>/dev/null | grep '\(pattern)' | grep -v grep | grep -v '\\[' | awk '{print $1}' | sort -n | head -1)
        [ -n "$pid" ] && kill -9 "$pid" 2>/dev/null || true
        sleep 1
        sh /var/minis/shared/start-all.sh
        """
        return try await runShell(command, timeout: 120)
    }

    static func currentPorts() async -> [String: Int] {
        guard (try? await installScripts()) != nil,
              let out = try? await runShell("sh /var/minis/shared/proxy-pool-manager.sh ports", timeout: 20) else { return [:] }
        var result: [String: Int] = [:]
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: "=")
            if parts.count == 2, let port = Int(parts[1]) { result[String(parts[0])] = port }
        }
        return result
    }

    static func healthCheck() async throws -> String {
        try await installScripts()
        let command = """
        echo '== 脚本版本 =='; echo '\(scriptVersion)'
        echo '== 脚本哈希 =='; (sha256sum /var/minis/shared/proxy-pool-manager.sh /var/minis/shared/start-all.sh /var/minis/shared/watchdog.sh 2>/dev/null || md5sum /var/minis/shared/proxy-pool-manager.sh /var/minis/shared/start-all.sh /var/minis/shared/watchdog.sh 2>/dev/null || echo '无哈希工具')
        echo '== 当前端口状态 =='; sh /var/minis/shared/proxy-pool-manager.sh ports
        echo '== 最近重启原因 =='; cat /var/minis/shared/proxy-pool-state/last-restart.txt 2>/dev/null || echo '暂无记录（旧脚本未记录）'
        echo '== 进程 =='; ps | grep -E 'workbuddy|tw2api|watchdog|proxy-pool-manager' | grep -v grep || true
        echo '== 端口探测 =='
        for p in $(sh /var/minis/shared/proxy-pool-manager.sh ports | cut -d= -f2); do wget -qO- -T 3 "http://127.0.0.1:$p/v1/models" >/dev/null 2>&1; echo "$p wget_exit=$?"; done
        echo '== 看门狗 =='; ps | grep -E '[w]atchdog|[p]roxy-pool-manager' || echo '未发现'
        echo '== 日志大小 =='; ls -l /var/minis/shared/logs/*.log 2>/dev/null || echo '无日志文件'
        echo '== 日志为0说明 =='; echo '旧脚本/重定向截断或进程未刷盘会造成0字节；新版改为追加写入并记录proxy-pool.log'
        echo '== 号池日志尾部 =='; tail -30 /var/minis/shared/logs/proxy-pool.log 2>/dev/null || echo '暂无'
        echo '== 脚本 =='; ls -l /var/minis/shared/proxy-pool-manager.sh /var/minis/shared/start-all.sh /var/minis/shared/watchdog.sh 2>/dev/null || true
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
    var quotaTitle = "额度/积分"
    var checkin = "—"
    var expiry = "—"
    var expiryTitle = "到期"
    var sourceNote = ""
    var httpCode: Int?
}

@MainActor
final class ProxyPoolViewModel: ObservableObject {
    @Published var statuses: [String: ProxyStatus] = [:]
    @Published var busy = false
    @Published var message = ""
    @Published var healthText = ""
    @Published var ports: [String: Int] = [:]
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
        ports = await ProxyPoolRuntime.currentPorts()
        for adapter in ProxyPoolCatalog.adapters where adapter.installedByDefault {
            statuses[adapter.id] = await fetchStatus(adapter)
        }
        message = "状态已刷新"
    }

    func startAll() async {
        busy = true; defer { busy = false }
        do {
            _ = try await ProxyPoolRuntime.startAll()
            ports = await ProxyPoolRuntime.currentPorts()
            message = "启动/自愈已执行，正在刷新状态"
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

    func restart(_ adapter: ProxyAdapter) async {
        busy = true; defer { busy = false }
        do {
            _ = try await ProxyPoolRuntime.restart(adapterId: adapter.id)
            ports = await ProxyPoolRuntime.currentPorts()
            statuses[adapter.id] = await fetchStatus(adapter)
            message = "\(adapter.name) 已重启并验端口"
        } catch { message = "\(adapter.name) 重启失败：\(error.localizedDescription)" }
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
        status.quotaTitle = adapter.id == "traework" ? "当前/总积分" : "剩余额度"
        status.expiryTitle = adapter.id == "traework" ? "将到期" : "到期"
        let health = await request(adapter, path: adapter.healthPath)
        status.httpCode = health.code
        status.online = health.code == 200
        status.detail = health.code.map { "HTTP \($0)" } ?? "连接失败"
        if health.code == 403 || health.code == 503 { markCooldown(adapter) }

        for path in adapter.overviewPaths {
            let result = await request(adapter, path: path)
            guard result.code == 200, let data = result.data,
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let root = object as? [String: Any] else { continue }
            if Self.applyExactStatus(root, adapterId: adapter.id, to: &status) {
                status.sourceNote = "实时接口 · \(Self.timeText(Date()))"
                break
            }
        }

        // WorkBuddy's public gateway may expose models only; quota then comes
        // from the local hub snapshot, explicitly labelled with its time.
        if adapter.id == "workbuddy", status.quota == "—" || status.checkin == "—" {
            if let snapshot = await fetchHubSnapshot() {
                let stale = Date().timeIntervalSince(snapshot.date) > 900
                var snapStatus = status
                if Self.applyExactStatus(snapshot.root, adapterId: adapter.id, to: &snapStatus, snapshot: true) {
                    if status.quota == "—" { status.quota = snapStatus.quota }
                    if status.checkin == "—" { status.checkin = snapStatus.checkin }
                    if status.expiry == "—" { status.expiry = snapStatus.expiry }
                    let models = snapStatus.sourceNote
                    status.sourceNote = (stale ? "旧快照（非实时）" : "本地快照") + " · \(Self.timeText(snapshot.date))" + (models.isEmpty ? "" : " · \(models)") + (snapshot.refreshNote.isEmpty ? "" : " · \(snapshot.refreshNote)")
                }
            }
        }
        if status.sourceNote.isEmpty, status.online {
            status.sourceNote = "仅确认在线，额度接口未返回"
        }
        return status
    }

    private func fetchHubSnapshot() async -> (root: [String: Any], date: Date, refreshNote: String)? {
        // Refresh is best-effort and local-only; never let it block reading
        // the existing snapshot, and never involve a model or credentials.
        var refreshNote = ""
        do {
            let out = try await ProxyPoolRuntime.runShell(
                "if [ -f /var/minis/shared/hub/refresh.sh ]; then sh /var/minis/shared/hub/refresh.sh 2>&1; echo __EXIT__=$?; else echo __EXIT__=127; echo refresh.sh不存在; fi",
                timeout: 20)
            if !out.contains("__EXIT__=0") {
                let tail = out.split(separator: "\n").suffix(2).joined(separator: " ")
                refreshNote = "刷新失败：" + String(ProxyPoolRuntime.redact(tail).prefix(80))
            }
        } catch {
            refreshNote = "刷新失败：" + String(ProxyPoolRuntime.redact(error.localizedDescription).prefix(80))
        }
        let command = """
        f=/var/minis/shared/hub/data/hub_data.json
        [ -f "$f" ] || exit 1
        echo "__MTIME__=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || echo 0)"
        cat "$f"
        """
        guard let output = try? await ProxyPoolRuntime.runShell(command, timeout: 20),
              let newline = output.firstIndex(of: "\n") else { return nil }
        let first = String(output[..<newline])
        let jsonText = String(output[output.index(after: newline)...])
        guard let data = jsonText.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any] else { return nil }
        var date: Date?
        if let raw = Self.exactValue(in: [root], keys: ["updatedAt", "fetchedAt", "timestamp", "time", "updated_at", "fetched_at"]) {
            date = Self.parseDate(raw)
        }
        if date == nil, first.hasPrefix("__MTIME__="),
           let epoch = TimeInterval(first.dropFirst("__MTIME__=".count)), epoch > 0 {
            date = Date(timeIntervalSince1970: epoch)
        }
        return (root, date ?? Date(), refreshNote)
    }

    private func request(_ adapter: ProxyAdapter, path: String) async -> (code: Int?, data: Data?) {
        guard let url = URL(string: "http://127.0.0.1:\(ports[adapter.id] ?? adapter.port)\(path)") else { return (nil, nil) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        req.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            return ((response as? HTTPURLResponse)?.statusCode, data)
        } catch { return (nil, nil) }
    }

    // MARK: Exact-field parsing (deterministic; no substring field guessing)

    private static let containerKeys = ["data", "overview", "summary", "result", "account", "domestic", "cn", "pool", "usage", "quota", "checkin", "checkIn", "sign", "dailyCheckin"]
    private static let accountArrayKeys = ["accounts", "accountList", "domesticAccounts", "cnAccounts", "items", "list"]

    private static func applyExactStatus(_ root: [String: Any], adapterId: String,
                                         to status: inout ProxyStatus, snapshot: Bool = false) -> Bool {
        // Hub snapshots may nest each platform under its own exact key.
        let scoped: [String: Any]
        if snapshot, adapterId == "workbuddy" {
            scoped = (root["workbuddy"] as? [String: Any])
                ?? (root["workBuddy"] as? [String: Any])
                ?? (root["wb"] as? [String: Any])
                ?? root
        } else if snapshot, adapterId == "traework" {
            scoped = (root["traework"] as? [String: Any])
                ?? (root["traeWork"] as? [String: Any])
                ?? (root["trae"] as? [String: Any])
                ?? root
        } else {
            scoped = root
        }

        let summaries = summaryRecords(scoped)
        let accounts = accountRecords(scoped)
        var found = false

        if adapterId == "traework" {
            let current = exactNumber(accounts: accounts, summaries: summaries,
                keys: ["credits", "currentCredits", "creditBalance", "remainingCredits", "points", "currentPoints", "remainingPoints", "balance"])
            let total = exactNumber(accounts: accounts, summaries: summaries,
                keys: ["totalCredits", "creditsTotal", "totalPoints", "pointsTotal", "quotaTotal", "totalQuota"])
            let expiring = exactNumber(accounts: accounts, summaries: summaries,
                keys: ["expireCredits", "expiringCredits", "creditsExpiring", "expiringSoonCredits", "expirePoints", "expiringPoints", "pointsExpiring"])
            if let current {
                status.quota = total.map { "\(numberText(current))/\(numberText($0))" } ?? numberText(current)
                found = true
            }
            if let expiring {
                var text = numberText(expiring)
                if let date = exactDate(accounts: accounts, summaries: summaries,
                    keys: ["expireAt", "expiresAt", "expiryAt", "expireTime", "creditsExpireAt", "pointsExpireAt", "expireDate"]) {
                    text += " · \(dateText(date))"
                }
                status.expiry = text
                found = true
            }
        } else {
            let remaining = exactNumber(accounts: accounts, summaries: summaries,
                keys: ["quotaRemaining", "remainingQuota", "quota", "remaining", "credits", "balance", "points"])
            let total = exactNumber(accounts: accounts, summaries: summaries,
                keys: ["quotaTotal", "totalQuota", "quotaLimit", "totalCredits", "totalPoints"])
            if let remaining {
                status.quota = total.map { "\(numberText(remaining))/\(numberText($0))" } ?? numberText(remaining)
                found = true
            }
            if let date = exactDate(accounts: accounts, summaries: summaries,
                keys: ["quotaExpireAt", "quotaExpiresAt", "expireAt", "expiresAt", "expiryAt", "validUntil", "tokenExpiresAt"]) {
                status.expiry = dateText(date)
                found = true
            }
            if snapshot, let models = exactNumber(accounts: [], summaries: summaries, keys: ["models", "modelCount"]) {
                status.sourceNote = "\(numberText(models)) 模型"
            }
        }

        if let checkin = exactCheckin(accounts: accounts, summaries: summaries) {
            var text = checkin
            if let next = exactDate(accounts: accounts, summaries: summaries,
                keys: ["nextCheckinAt", "nextCheckInAt", "nextCheckinTime", "nextCheckInTime", "nextSignAt", "nextSignTime"]) {
                text += " · 下次 \(dateText(next))"
            }
            status.checkin = text
            found = true
        }
        return found
    }

    private static func summaryRecords(_ root: [String: Any]) -> [[String: Any]] {
        var records = [root]
        for key in containerKeys {
            if let dict = root[key] as? [String: Any] {
                records.append(dict)
                for nestedKey in containerKeys {
                    if let nested = dict[nestedKey] as? [String: Any] { records.append(nested) }
                }
            }
        }
        return records
    }

    private static func accountRecords(_ root: [String: Any]) -> [[String: Any]] {
        var records: [[String: Any]] = []
        func collect(from dict: [String: Any], depth: Int) {
            guard depth <= 3 else { return }
            for key in accountArrayKeys {
                if let array = dict[key] as? [Any] {
                    records.append(contentsOf: array.compactMap { $0 as? [String: Any] })
                }
            }
            for key in containerKeys {
                if let nested = dict[key] as? [String: Any] { collect(from: nested, depth: depth + 1) }
            }
        }
        collect(from: root, depth: 0)
        return records
    }

    private static func exactValue(in records: [[String: Any]], keys: [String]) -> Any? {
        for key in keys {
            for record in records {
                if let value = record[key], !(value is NSNull) { return value }
            }
        }
        return nil
    }

    private static func exactNumber(accounts: [[String: Any]], summaries: [[String: Any]], keys: [String]) -> Double? {
        // Account-level values win and are summed across accounts; summary
        // totals are only a fallback, so the two layers never double-count.
        for key in keys {
            let values = accounts.compactMap { number($0[key]) }
            if !values.isEmpty { return values.reduce(0, +) }
        }
        for key in keys {
            for record in summaries {
                if let value = number(record[key]) { return value }
            }
        }
        return nil
    }

    private static func exactDate(accounts: [[String: Any]], summaries: [[String: Any]], keys: [String]) -> Date? {
        for key in keys {
            let dates = accounts.compactMap { $0[key].flatMap(parseDate) }
            if let earliest = dates.min() { return earliest }
        }
        for key in keys {
            for record in summaries {
                if let raw = record[key], let date = parseDate(raw) { return date }
            }
        }
        return nil
    }

    private static func exactCheckin(accounts: [[String: Any]], summaries: [[String: Any]]) -> String? {
        let boolKeys = ["checkedIn", "checked_in", "checkinDone", "checkInDone", "hasCheckedIn", "signedIn", "isCheckedIn", "checkedInToday", "todayCheckedIn", "isSigned", "signDone", "checkInSuccess", "checkinSuccess", "success", "done", "completed"]
        for key in boolKeys {
            let values = accounts.compactMap { bool($0[key]) }
            if !values.isEmpty {
                let done = values.filter { $0 }.count
                if values.count == 1 { return done == 1 ? "已签到" : "未签到" }
                return done == values.count ? "已签到" : "\(done)/\(values.count) 已签"
            }
        }
        for key in boolKeys {
            for record in summaries {
                if let value = bool(record[key]) { return value ? "已签到" : "未签到" }
            }
        }
        let statusKeys = ["checkinStatus", "checkInStatus", "checkin", "checkIn", "signStatus", "dailyCheckinStatus", "todayCheckin"]
        for key in statusKeys {
            for record in accounts + summaries {
                guard let raw = record[key] else { continue }
                if let value = bool(raw) { return value ? "已签到" : "未签到" }
                if let text = raw as? String {
                    let lower = text.lowercased()
                    if ["success", "done", "checked", "signed", "ok", "已签到", "完成", "签到成功", "已完成"].contains(lower) { return "已签到" }
                    if ["pending", "todo", "unchecked", "unsigned", "未签到"].contains(lower) { return "未签到" }
                    if !text.isEmpty, text.count <= 12 { return text }
                }
            }
        }
        // Numeric 1/0 and a check-in timestamp from today are also exact evidence.
        for key in boolKeys + statusKeys {
            for record in accounts + summaries {
                if let value = number(record[key]) { return value != 0 ? "已签到" : "未签到" }
            }
        }
        for key in ["checkinAt", "checkInAt", "checkedInAt", "signAt", "lastCheckinAt", "lastCheckInAt"] {
            for record in accounts + summaries {
                if let raw = record[key], let date = parseDate(raw),
                   Calendar(identifier: .gregorian).isDateInToday(date) { return "已签到" }
            }
        }
        return nil
    }

    private static func number(_ value: Any?) -> Double? {
        guard let value, !(value is NSNull), bool(value) == nil else { return nil }
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static func bool(_ value: Any?) -> Bool? {
        guard let value, !(value is NSNull) else { return nil }
        if CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() {
            return (value as? NSNumber)?.boolValue
        }
        if let text = value as? String {
            switch text.lowercased() {
            case "true", "yes": return true
            case "false", "no": return false
            default: return nil
            }
        }
        return nil
    }

    private static func parseDate(_ value: Any) -> Date? {
        if let number = number(value) {
            // Seconds or milliseconds since epoch; reject implausible values.
            let seconds = number > 10_000_000_000 ? number / 1000 : number
            guard seconds > 946_684_800, seconds < 4_102_444_800 else { return nil }
            return Date(timeIntervalSince1970: seconds)
        }
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        // Go zero time means "no date recorded", never a real expiry.
        if trimmed.hasPrefix("0001-01-01") || trimmed.isEmpty { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: trimmed) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: trimmed) { return date }
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        // Numeric 1/0 and a check-in timestamp from today are also exact evidence.
        for key in boolKeys + statusKeys {
            for record in accounts + summaries {
                if let value = number(record[key]) { return value != 0 ? "已签到" : "未签到" }
            }
        }
        for key in ["checkinAt", "checkInAt", "checkedInAt", "signAt", "lastCheckinAt", "lastCheckInAt"] {
            for record in accounts + summaries {
                if let raw = record[key], let date = parseDate(raw),
                   Calendar(identifier: .gregorian).isDateInToday(date) { return "已签到" }
            }
        }
        return nil
    }

    private static func numberText(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private static func timeText(_ date: Date) -> String { dateText(date) }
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
            ProxyWebSheet(adapter: adapter, port: vm.ports[adapter.id] ?? adapter.port)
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
                Text("\(vm.ports[adapter.id] ?? adapter.port) · \(status.detail)").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                metric(status.quotaTitle, status.quota)
                metric("签到", status.checkin)
                metric(status.expiryTitle, status.expiry)
            }
            if !status.sourceNote.isEmpty {
                Text(status.sourceNote).font(.caption).foregroundStyle(.secondary)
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
                Button("重启") { Task { await vm.restart(adapter) } }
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
            return "\(adapter.name) port=\(vm.ports[adapter.id] ?? adapter.port) online=\(s?.online ?? false) http=\(s?.httpCode.map(String.init) ?? "-") quota=\(s?.quota ?? "-") checkin=\(s?.checkin ?? "-") expiry=\(s?.expiry ?? "-") source=\(s?.sourceNote ?? "-")"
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
    let port: Int
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(adapter.loginGuide)
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                ProxyWebView(url: adapter.panelURL(port: port))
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
