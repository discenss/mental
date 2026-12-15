#if DEBUG
import Foundation
import UIKit

/// QA-вход для Debug-сборки (#54): сессия из launch-аргументов, без Apple/Google.
///
/// В Release/Beta этого кода нет (`#if DEBUG`). Аргументы приходят из UI-теста
/// (`VergeUITests`) или из `xcrun simctl launch … -verge_qa_token <JWT>`; токен выдаёт
/// локальный бэкенд (`qa/iphone/serve.py`), с боевым сервером он не работает.
///
/// - `-verge_qa_reset YES` — стереть сессию и всё локальное состояние приложения;
/// - `-verge_qa_token <JWT>` — положить токен в Keychain, пропустить welcome;
/// - `-verge_qa_onboarded YES|NO` — считать онбординг пройденным;
/// - `-verge_qa_no_animations YES` — выключить анимации UIKit (стабильные скриншоты).
enum QABootstrap {
    #if targetEnvironment(simulator)
    /// Present the regular catalogue once, then leave all navigation to the reviewer.
    @MainActor static var openPrograms = ProcessInfo.processInfo.environment["VERGE_OPEN_PROGRAMS"] == "1"
    #endif

    static func apply(defaults: UserDefaults = .standard) {
        let args = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: "-\(name)"), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if value("verge_qa_reset") == "YES" {
            Keychain.removeAll()
            // всё локальное состояние: welcome/онбординг, «лист недели уже показан», язык…
            if let domain = Bundle.main.bundleIdentifier {
                defaults.removePersistentDomain(forName: domain)
            }
        }
        if let token = value("verge_qa_token"), !token.isEmpty {
            Keychain.set(token, for: .accessToken)
            defaults.set(true, forKey: "ridge_seen_welcome")
            defaults.set(value("verge_qa_onboarded") == "YES", forKey: "ridge_completed_onboarding")
        }
        if value("verge_qa_no_animations") == "YES" {
            UIView.setAnimationsEnabled(false)
        }
    }
}
#endif
