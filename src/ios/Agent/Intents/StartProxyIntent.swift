import AppIntents
import Foundation

/// Native no-model action: starts the local WorkBuddy/TraeWork gateways by
/// running the user's existing start script inside iSH.
struct StartProxyIntent: AppIntent {
    static var title: LocalizedStringResource = "启动反代"
    static var description = IntentDescription("启动 Minis 本地 WorkBuddy 与 TraeWork 反代，不调用模型、不花余额。")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        do {
            _ = try await ProxyPoolRuntime.startAll()
            let message = "反代启动命令已执行"
            return .result(value: message, dialog: IntentDialog(stringLiteral: message))
        } catch {
            let message = "反代启动失败：\(error.localizedDescription)"
            return .result(value: message, dialog: IntentDialog(stringLiteral: message))
        }
    }
}
