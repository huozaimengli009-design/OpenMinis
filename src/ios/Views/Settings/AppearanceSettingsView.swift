//
//  AppearanceSettingsView.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  Settings > Appearance: theme, app icon, language (supportedLanguages - also
//  edited by scripts/register_locale.py), font scale and related toggles.
//  Opened from SettingsSheet.
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI
#if os(iOS)
import Combine
import PhotosUI
#endif

// MARK: - Appearance Settings

private struct AppIconOption: Identifiable {
    let id: Int
    let title: String
    let subtitle: String
    let iconName: String?  // nil = automatic (default asset catalog icon)
    let imageName: String  // bundle image file name for preview
}

private struct LanguageOption: Identifiable {
    let id: String   // language code, "" = system
    let name: String  // native name
    let flag: String
}

// Native names are deliberately NOT localized: a language picker shows each
// option in its own language so a user who cannot read the current UI language
// can still find theirs.
//
// [T-ios-inapp-language-string-localized] zh-Hant was missing even though the
// catalog carries a full Traditional Chinese translation, so those users could
// not select it in-app; es is new. Every id here must have a matching .lproj in
// the bundle — `Bundle.setLanguage(_:)` looks the directory up by this string
// and silently falls back to the system language if it is absent.
private let supportedLanguages: [LanguageOption] = [
    LanguageOption(id: "",       name: "System", flag: ""),
    LanguageOption(id: "en",     name: "English", flag: "🇺🇸"),
    LanguageOption(id: "zh-Hans", name: "简体中文", flag: "🇨🇳"),
    LanguageOption(id: "zh-Hant", name: "繁體中文", flag: "🇭🇰"),
    LanguageOption(id: "ja",     name: "日本語", flag: "🇯🇵"),
    LanguageOption(id: "ko",     name: "한국어", flag: "🇰🇷"),
    LanguageOption(id: "es",     name: "Español", flag: "🇪🇸"),
    LanguageOption(id: "fr",     name: "Français", flag: "🇫🇷"),
    LanguageOption(id: "de",     name: "Deutsch", flag: "🇩🇪"),
    LanguageOption(id: "ru",     name: "Русский", flag: "🇷🇺"),
    LanguageOption(id: "id",     name: "Bahasa Indonesia", flag: "🇮🇩"),
    LanguageOption(id: "ms",    name: "Bahasa Melayu", flag: "🇲🇾"),
    LanguageOption(id: "fil",   name: "Filipino", flag: "🇵🇭"),
    LanguageOption(id: "th",    name: "ไทย", flag: "🇹🇭"),
    LanguageOption(id: "tr",    name: "Türkçe", flag: "🇹🇷"),
    LanguageOption(id: "pl",    name: "Polski", flag: "🇵🇱"),
    LanguageOption(id: "ro",    name: "Română", flag: "🇷🇴"),
    LanguageOption(id: "pt-BR", name: "Português (Brasil)", flag: "🇧🇷"),
    LanguageOption(id: "hr",    name: "Hrvatski", flag: "🇭🇷"),
    LanguageOption(id: "nl",    name: "Nederlands", flag: "🇳🇱"),
    LanguageOption(id: "it",    name: "Italiano", flag: "🇮🇹"),
    LanguageOption(id: "hu",    name: "Magyar", flag: "🇭🇺"),
    LanguageOption(id: "cs",    name: "Čeština", flag: "🇨🇿"),
    LanguageOption(id: "fa",    name: "فارسی", flag: "🇮🇷"),
    LanguageOption(id: "ar",    name: "العربية", flag: "🇸🇦"),
]

private struct FontScaleRow: View {
    let label: String
    @Binding var level: FontScaleLevel

    private static let cases = FontScaleLevel.allCases
    private let stepCount = FontScaleRow.cases.count  // 5

    private var currentIndex: Int {
        Self.cases.firstIndex(of: level) ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // `label` is a fixed English identifier ("Chat Input" etc.);
            // wrap in LocalizedStringKey so SwiftUI looks it up in the
            // String Catalog instead of rendering the verbatim English.
            Text(LocalizedStringKey(label))
            HStack(spacing: 12) {
                Button {
                    let idx = currentIndex - 1
                    if idx >= 0 {
                        level = Self.cases[idx]
                    }
                } label: {
                    Text("A")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                SteppedSlider(value: currentIndex, steps: stepCount) { newIndex in
                    if newIndex >= 0, newIndex < Self.cases.count {
                        let newLevel = Self.cases[newIndex]
                        if newLevel != level { level = newLevel }
                    }
                }

                Button {
                    let idx = currentIndex + 1
                    if idx < Self.cases.count {
                        level = Self.cases[idx]
                    }
                } label: {
                    Text("A")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }
}

/// A custom stepped slider that supports both drag and tap-to-snap.
/// Uses local gesture state to avoid layout feedback loops from SwiftUI's Slider.
private struct SteppedSlider: View {
    let value: Int
    let steps: Int
    let onChanged: (Int) -> Void

    private let trackHeight: CGFloat = 4
    private let thumbSize: CGFloat = 22
    private let tickSize: CGFloat = 6

    @State private var dragValue: Int?

    private var displayValue: Int { dragValue ?? value }

    var body: some View {
        GeometryReader { geo in
            let totalW = geo.size.width
            let midY = geo.size.height / 2
            let maxStep = CGFloat(steps - 1)

            ZStack(alignment: .leading) {
                // Track background
                Capsule()
                    .fill(Color(.systemFill))
                    .frame(height: trackHeight)
                    .position(x: totalW / 2, y: midY)

                // Filled portion
                let fillW = maxStep > 0 ? totalW * CGFloat(displayValue) / maxStep : 0
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: fillW, height: trackHeight)
                    .position(x: fillW / 2, y: midY)

                // Tick marks
                ForEach(0..<steps, id: \.self) { i in
                    let x = maxStep > 0 ? totalW * CGFloat(i) / maxStep : 0
                    Circle()
                        .fill(i <= displayValue ? Color.accentColor : Color(.systemFill))
                        .frame(width: tickSize, height: tickSize)
                        .position(x: x, y: midY)
                }

                // Thumb
                let thumbX = maxStep > 0 ? totalW * CGFloat(displayValue) / maxStep : 0
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .frame(width: thumbSize, height: thumbSize)
                    .position(x: thumbX, y: midY)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let step = stepFromX(drag.location.x, width: totalW)
                        if step != dragValue { dragValue = step }
                    }
                    .onEnded { drag in
                        let step = stepFromX(drag.location.x, width: totalW)
                        dragValue = nil
                        onChanged(step)
                    }
            )
        }
        .frame(height: thumbSize + 8)
    }

    private func stepFromX(_ x: CGFloat, width: CGFloat) -> Int {
        guard width > 0, steps > 1 else { return 0 }
        let fraction = x / width
        let clamped = min(max(fraction, 0), 1)
        return Int((clamped * CGFloat(steps - 1)).rounded())
    }
}

struct AppearanceSettingsView: View {
    @AppStorage("appearanceMode") private var appearanceMode: Int = 0
    @AppStorage("appIconMode") private var appIconMode: Int = 0
    @AppStorage("appLanguage") private var appLanguage: String = ""
    @AppStorage("launchScreen") private var launchScreen: Int = 0  // 0=Auto, 1=Last Session, 2=New Chat, 3=Home
    /// [FIX-261108-01] The global auto-grouping switch. @AppStorage writes the
    /// same UserDefaults key title generation reads, and it observes the key,
    /// so a change made in the Move-to-Group sheet or by minis-config shows
    /// here at once.
    @AppStorage(AutoGroupingSetting.key) private var autoGroupingOn = AutoGroupingSetting.defaultValue
    @AppStorage("toolPreviewEnabled") private var toolPreviewEnabled: Bool = true
    /// [FEAT-261024-04] Show Unread Section / its size.
    @ObservedObject private var unreadSection = UnreadSectionModel.shared
    /// [FEAT-261107-09] The section follows the Recent rules.
    private var isRecent: Bool { UnreadPartition.mode == .recent }
    /// 0 = Return inserts a newline (default), 1 = Return sends the message.
    @AppStorage("returnKeyBehavior") private var returnKeyBehavior: Int = 0
    /// When true, holds `UIApplication.isIdleTimerDisabled` while any session
    /// is running a task. See `KeepScreenAwakeController`.
    #if os(macOS)
    /// Keep Mac Awake (M-16): on by default; read by `KeepAlive.keepMacAwake`.
    @AppStorage(KeepAlive.keepAwakeKey) private var keepScreenAwakeDuringTasks: Bool = true
    #else
    @AppStorage("keepScreenAwakeDuringTasks") private var keepScreenAwakeDuringTasks: Bool = false
    /// [T-always-on-idle-setting] Screen Saver: seconds without a touch before
    /// the black screen, 0 = Off (default). See `AlwaysOnController.idleDelay`.
    @AppStorage(AlwaysOnController.idleSecondsKey) private var alwaysOnIdleSeconds: Int = 0
    #endif
    /// [T-keyboard-auto-pop default flip] When true, the input field becomes
    /// the first responder ~1.5 s after the model finishes a reply (the
    /// historical behavior). ON by default — most users want the composer
    /// ready for a follow-up immediately. Existing users who explicitly
    /// toggled OFF keep their stored false; users who never opened the
    /// toggle get the new ON default via @AppStorage's fallback.
    @AppStorage("chat.autoFocusAfterReply") private var autoFocusAfterReply: Bool = true
    /// [T-stop-confirm] Ask before the composer's stop button stops a running
    /// task. Read by ChatSendButton through `StopConfirmPolicy.settingsKey`;
    /// [T-stop-mode-longpress] OFF by default, also set from the stop button's long-press.
    @AppStorage(StopConfirmPolicy.settingsKey) private var confirmBeforeStopping: Bool = StopConfirmPolicy.defaultValue
    // [FIX-261106-06] The only way back from "Compact & Enable Auto-Compact".
    @AppStorage(AIChatViewModel.autoCompactKey) private var autoCompact: Bool = false
    /// [T-thinking-auto-expand-toggle] When true (default, historical
    /// behavior) a NEW streaming thinking block auto-expands while reasoning
    /// streams. When false it stays collapsed until tapped. Read at
    /// block-mount time in ThinkingBlockView.
    @AppStorage("chat.autoExpandThinking") private var autoExpandThinking: Bool = true
    /// [T-fold-consecutive-tools] Mirrors `ToolFoldPlanner.settingsKey`.
    @AppStorage(ToolFoldPlanner.settingsKey) private var foldConsecutiveTools: Bool = ToolFoldPlanner.defaultValue
    #if os(iOS)
    /// [FEAT-261108-03] Master switch of in-app floating windows (default on).
    @AppStorage(FloatingWindowSettings.enabledKey) private var floatingWindowsEnabled: Bool = true
    #endif
    @ObservedObject private var fontSettings = FontSettings.shared

    #if os(iOS)
    private var currentIcon: AppIconOption {
        appIconOptions.first { $0.id == appIconMode } ?? appIconOptions[0]
    }
    #endif
    private var currentLanguage: LanguageOption {
        supportedLanguages.first { $0.id == appLanguage } ?? supportedLanguages[0]
    }

    /// Settings' choices, plus a value set from `minis-config` that is not one
    /// of them, so the picker never shows an empty selection.
    #if os(iOS)
    private var screenSaverChoices: [Int] {
        let base = AlwaysOnController.idleChoices
        return base.contains(alwaysOnIdleSeconds) ? base : (base + [alwaysOnIdleSeconds]).sorted()
    }

    private static func screenSaverLabel(_ seconds: Int) -> String {
        switch seconds {
        case ..<1: return AppLocalized("Off")
        case 30: return AppLocalized("After 30 Seconds")
        case 60: return AppLocalized("After 1 Minute")
        case 120: return AppLocalized("After 2 Minutes")
        case 300: return AppLocalized("After 5 Minutes")
        default: return String(format: AppLocalized("After %d Seconds"), seconds)
        }
    }
    #endif

    var body: some View {
        SettingsList {
            #if os(macOS)
            // The Mac's menu bar icon, login item and update switches.
            DesktopSection()
            #endif
            Section {
                Picker("Theme", selection: $appearanceMode) {
                    Text("System").tag(0)
                    Text("Light").tag(1)
                    Text("Dark").tag(2)
                }
                // [UI-261108-03] The default (drop-down) style like Launch
                // Session, not a segmented row: the side-by-side segments were
                // easy to hit by mistake while scrolling.
            } header: {
                Text("Theme")
            } footer: {
                Text("Override the system appearance for this app.")
            }
            .onChange(of: appearanceMode) { _ in
                #if os(macOS)
                AppearanceMode.apply()
                #else
                guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
                windowScene.windows.forEach { window in
                    window.overrideUserInterfaceStyle = appearanceMode == 1 ? .light : appearanceMode == 2 ? .dark : .unspecified
                }
                #endif
            }

            Section {
                Picker("Launch Session", selection: $launchScreen) {
                    Text("Auto").tag(0)
                    Text("Last Session").tag(1)
                    Text("New Chat").tag(2)
                    Text("Home").tag(3)
                }
            } header: {
                Text("Launch Session")
            } footer: {
                Text("Choose what to show when the app starts. \"Auto\" opens a new chat if the last session is older than 15 minutes.")
            }

            // [FIX-261108-01] The global auto-grouping switch, default OFF:
            // it moves user data, so the user opts in. Same key as the first
            // row of the Move-to-Group sheet and minis-config
            // `chat.autoGrouping` (AutoGroupingSetting). No
            // pendingSettingsReopen dance here: that exists only because
            // appLanguage rebuilds the root via .id(); a plain toggle has no
            // such side effect.
            Section {
                Toggle("Global Auto-Grouping", isOn: $autoGroupingOn)
            } header: {
                Text("Grouping")
            } footer: {
                Text("When a chat's title is first generated, also file it into the best-matching group. Runs once per chat and leaves the chat ungrouped when nothing matches.")
            }

            // [FEAT-261024-04] The home list's Unread section. On by default.
            Section {
                // [FEAT-261107-09] Named after the rules the section follows.
                Toggle(isOn: $unreadSection.isEnabled) {
                    isRecent ? Text("Show Recent Section") : Text("Show Unread Section")
                }
                if unreadSection.isEnabled {
                    Picker(selection: $unreadSection.maxVisible) {
                        ForEach(UnreadSectionModel.sizeChoices, id: \.self) { n in
                            Text(verbatim: "\(n)").tag(n)
                        }
                    } label: {
                        isRecent ? Text("Recent Section Size") : Text("Unread Section Size")
                    }
                }
            } footer: {
                // [FEAT-261028-02] ...and only with enough pinned chats and groups above it.
                if isRecent {
                    Text("Unread chats, running chats and chats active in the last hour also show at the top of the list and keep their usual place too. Once read, they stay there, dimmed, until an hour after their last activity. The section appears only when there are more than \(UnreadPartition.enableAbove) pinned chats and groups.")
                } else {
                    Text("Chats with new replies also show at the top of the list and keep their usual place too. Once read, they stay at the top, dimmed, until you come back to the app 30 or more minutes later. The section appears only when there are more than \(UnreadPartition.enableAbove) pinned chats and groups.")
                }
            }

            #if os(iOS)
            // [FEAT-261108-03] Off: every "Floating Window" button disappears,
            // open windows close, and agent --float requests open the
            // ordinary preview.
            Section {
                Toggle("Floating Windows", isOn: $floatingWindowsEnabled)
            } footer: {
                Text("Web pages, images, videos and audio can shrink into a small window that floats over the chat it belongs to. Turn off to always open the usual preview.")
            }
            #endif

            Section {
                Picker(AppLocalized("Return Key"), selection: $returnKeyBehavior) {
                    Text(AppLocalized("Newline")).tag(0)
                    Text(AppLocalized("Send")).tag(1)
                }
            } header: {
                Text("Return Key")
            } footer: {
                Text("Choose whether the Return key in the chat input inserts a newline or sends the message. Hardware Shift+Return always inserts a newline.")
            }

            #if os(macOS)
            // M-16: no screen saver; while a task runs the Mac does not idle-sleep.
            Section {
                Toggle(String(localized: "Keep Mac Awake"), isOn: $keepScreenAwakeDuringTasks)
                    .onChange(of: keepScreenAwakeDuringTasks) { _ in KeepAlive.keepAwakeSettingChanged() }
            } footer: {
                Text("While a task is running, the Mac does not go to sleep on its own. The display still turns off as usual.")
            }
            #else
            Section {
                Toggle(AppLocalized("Keep Screen Awake"), isOn: $keepScreenAwakeDuringTasks)
                // [T-always-on-idle-setting] One picker instead of a toggle plus a
                // duration: "Off" is the toggle. Shown only with the switch on —
                // it has no effect otherwise (a chat's … menu override still
                // uses it, which the footer says).
                if keepScreenAwakeDuringTasks {
                    Picker(AppLocalized("Screen Saver"), selection: $alwaysOnIdleSeconds) {
                        ForEach(screenSaverChoices, id: \.self) { seconds in
                            Text(Self.screenSaverLabel(seconds)).tag(seconds)
                        }
                    }
                }
            } header: {
                Text("Keep Screen Awake")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Prevent the screen from sleeping while any session is running a task. May increase battery drain.")
                    // [T-always-on] Kept as a second line so the sentence above
                    // keeps its existing translations.
                    Text("Screen Saver: after the chosen time without a touch, the chat on screen turns black and shows only the current step; tap anywhere to return. Staying in the foreground helps tasks run faster. Use “Keep Screen On” in a chat's … menu to turn it on or off for that chat only.")
                }
            }
            #endif

            Section {
                Toggle(AppLocalized("Auto-Focus Input After Reply"), isOn: $autoFocusAfterReply)
            } header: {
                Text("Auto-Focus Input After Reply")
            } footer: {
                Text("When on, the keyboard pops up automatically after the model finishes replying so the input is ready for a follow-up. On by default; turn off if you prefer to read the response without an unexpected keyboard.")
            }

            Section {
                Toggle(AppLocalized("Confirm Before Stopping"), isOn: $confirmBeforeStopping)
            } header: {
                Text("Confirm Before Stopping")
            } footer: {
                Text("Ask for confirmation when you tap the stop button while a task is running, so an accidental tap does not end a long run. Off by default. You can also long-press the stop button to switch.")
            }

            Section {
                Toggle(AppLocalized("Auto-Compact"), isOn: $autoCompact)
            } header: {
                Text("Context")
            } footer: {
                Text("When a chat nears its model's context limit, compact older messages into a summary and send without asking. Off by default: Minis asks first. The \"Compact & Enable Auto-Compact\" button turns this on.")
            }

            Section {
                Toggle(AppLocalized("Tool Preview Window"), isOn: $toolPreviewEnabled)
            } header: {
                Text("Tool Status Bar")
            } footer: {
                Text("Show a live preview thumbnail alongside the tool status bar during agent execution.")
            }

            // [T-thinking-auto-expand-toggle] Whether a NEW streaming thinking
            // block opens expanded (historical behavior, default) or stays
            // collapsed. Only affects the streaming auto-expand; manual taps
            // always work either way.
            Section {
                Toggle(AppLocalized("Expand Thinking While Streaming"), isOn: $autoExpandThinking)
            } header: {
                Text("Deep Thinking")
            } footer: {
                Text("When on, a new thinking block expands automatically while the model is reasoning and collapses when it finishes. When off, thinking blocks stay collapsed — tap one to read it.")
            }

            // [T-fold-consecutive-tools] Fold a run of 3+ tool calls that a
            // reply follows into one "Ran N tools" line.
            Section {
                Toggle(AppLocalized("Fold Consecutive Tool Calls"), isOn: $foldConsecutiveTools)
                    .onChange(of: foldConsecutiveTools) { _ in
                        // Re-lay out an open chat (iPad split view) right away.
                        NotificationCenter.default.post(name: .messageListNeedsResnapshot, object: nil)
                    }
            } header: {
                Text("Tool Calls")
            } footer: {
                Text("Consecutive tool calls are shown as one line. Tap it to see each call.")
            }

            Section {
                FontScaleRow(
                    label: "Chat Input",
                    level: $fontSettings.chatInputScale
                )
                FontScaleRow(
                    label: "Message Text",
                    level: $fontSettings.messageBaseScale
                )
                FontScaleRow(
                    label: "App Base",
                    level: $fontSettings.appBaseScale
                )
                if fontSettings.isModified {
                    Button("Reset to Defaults") {
                        fontSettings.resetToDefaults()
                    }
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            } header: {
                Text("Font Size")
            } footer: {
                Text("Scale fonts for chat input, message content, and general app text. Changes apply immediately.")
            }

            #if os(iOS)
            ZhixingAppearanceExtrasSection()
            #endif

            // [UI-261108-03] App icon and language are long lists, so each has
            // its own page; this page shows the current choice.
            Section {
                #if os(iOS)
                if UIApplication.shared.supportsAlternateIcons {
                    NavigationLink {
                        AppIconPickerView()
                    } label: {
                        LabeledContent {
                            Text(LocalizedStringKey(currentIcon.title))
                        } label: {
                            Text("App Icon")
                        }
                    }
                }
                #endif
                NavigationLink {
                    LanguagePickerView()
                } label: {
                    LabeledContent {
                        // The System row's name is localized; the others are native names.
                        currentLanguage.id.isEmpty ? Text("System") : Text(verbatim: currentLanguage.name)
                    } label: {
                        Text("Language")
                    }
                }
            }


        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
        #if os(iOS)
        .background(InteractivePopGestureDisabler())
        #endif
    }

}

#if os(iOS)
private let appIconOptions: [AppIconOption] = [
    AppIconOption(id: 0, title: "Automatic", subtitle: "Follows system", iconName: nil, imageName: "AlternateIcons/AppIcon-Light"),
    AppIconOption(id: 1, title: "Light", subtitle: "Always light", iconName: "AppIcon-Light", imageName: "AlternateIcons/AppIcon-Light"),
    AppIconOption(id: 2, title: "Dark", subtitle: "Always dark", iconName: "AppIcon-Dark", imageName: "AlternateIcons/AppIcon-Dark"),
    AppIconOption(id: 3, title: "Light (Legacy)", subtitle: "Classic light icon", iconName: "AppIcon-LegacyLight", imageName: "AlternateIcons/AppIcon-LegacyLight"),
    AppIconOption(id: 4, title: "Dark (Legacy)", subtitle: "Classic dark icon", iconName: "AppIcon-LegacyDark", imageName: "AlternateIcons/AppIcon-LegacyDark"),
]

/// [UI-261108-03] Settings > Appearance > App Icon.
private struct AppIconPickerView: View {
    @AppStorage("appIconMode") private var appIconMode: Int = 0

    var body: some View {
        SettingsList {
            Section {
                ForEach(appIconOptions) { option in
                    Button {
                        guard appIconMode != option.id else { return }
                        appIconMode = option.id
                        UIApplication.shared.setAlternateIconName(option.iconName) { error in
                            if let error = error {
                                print("[AppIcon] Failed to set icon: \(error.localizedDescription)")
                            }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            if let img = UIImage(named: option.imageName) {
                                Image(uiImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 60, height: 60)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(Color.primary.opacity(0.15), lineWidth: 0.5)
                                    )
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                // `option.title` / `option.subtitle` are fixed English
                                // keys ("Automatic", "Light", "Always light", etc.).
                                // Wrap in LocalizedStringKey so the catalog lookup kicks
                                // in — Text(String) would render them verbatim.
                                Text(LocalizedStringKey(option.title))
                                    .foregroundStyle(.primary)
                                Text(LocalizedStringKey(option.subtitle))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if appIconMode == option.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.blue)
                                    .font(.title3)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    // The list tints a button's whole label; the rows are text, not links.
                    .tint(.primary)
                }
            } footer: {
                Text("\"Automatic\" uses the system icon which adapts to Dark Mode on iOS 18+.")
            }
        }
        .navigationTitle("App Icon")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif

/// [UI-261108-03] Settings > Appearance > Language. Picking a language rebuilds
/// the whole app, which then reopens Settings on the Appearance page.
/// Internal (not private) so the Mac's `appearance/language` route can open it.
struct LanguagePickerView: View {
    @AppStorage("appLanguage") private var appLanguage: String = ""

    var body: some View {
        SettingsList {
            Section {
                ForEach(supportedLanguages) { lang in
                    Button {
                        // Persist a reopen-hint BEFORE flipping appLanguage —
                        // the @AppStorage write triggers the root
                        // `.id(appLanguage)` rebuild in MinisApp.swift, which
                        // drops the entire view tree including the Settings
                        // sheet. ContentView/SettingsSheet read this flag on
                        // re-mount and reopen the sheet + push back to the
                        // Appearance page so the user lands where they were
                        // with all strings rendered in the new language.
                        UserDefaults.standard.set("appearance", forKey: "pendingSettingsReopen")
                        // [T-ios-stacknav-transition-attributegraph-race] The
                        // `.id(appLanguage)` re-key below is the app's only
                        // unconditional WHOLE-TREE teardown, and a chat can be
                        // streaming underneath this sheet while it happens —
                        // the same hosting-subgraph race the push/pop observers
                        // guard, with every mounted vm outgoing at once. Pin
                        // them all across the re-mount. No-ops when nothing is
                        // processing, which is the overwhelmingly common case.
                        ViewModelCache.shared.suspendAllForTreeRemount()
                        appLanguage = lang.id
                        Bundle.setLanguage(lang.id.isEmpty ? nil : lang.id)
                        #if os(macOS)
                        // The Mac's per-app language, read when the app starts.
                        if lang.id.isEmpty {
                            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
                        } else {
                            UserDefaults.standard.set([lang.id], forKey: "AppleLanguages")
                        }
                        #endif
                    } label: {
                        HStack(spacing: 12) {
                            if !lang.flag.isEmpty {
                                Text(lang.flag).font(.title2)
                            } else {
                                Image(systemName: "globe")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28)
                            }
                            // "System" is the one name shown in the current language.
                            (lang.id.isEmpty ? Text("System") : Text(verbatim: lang.name))
                                .foregroundStyle(.primary)
                            Spacer()
                            if appLanguage == lang.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.blue)
                                    .fontWeight(.semibold)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(.primary)
                    .settingsRowButton()
                }
            } footer: {
                Text("Override the display language for this app. \"System\" follows your device language.")
                #if os(macOS)
                Text("Minis uses the new language the next time it starts.")
                #endif
            }
        }
        .navigationTitle("Language")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if os(iOS)
/// Disables the navigation controller's interactive pop gesture on the hosting page
/// to prevent conflict with horizontal Slider drag.
private struct InteractivePopGestureDisabler: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = GestureDisablerView()
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}

    private class GestureDisablerView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            setPopGesture(enabled: false)
        }
        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil { setPopGesture(enabled: true) }
        }
        private func setPopGesture(enabled: Bool) {
            // Walk the responder chain to find the UINavigationController
            var responder: UIResponder? = self
            while let r = responder {
                if let nav = r as? UINavigationController {
                    nav.interactivePopGestureRecognizer?.isEnabled = enabled
                    return
                }
                responder = r.next
            }
        }
    }
}
#endif

// MARK: - Zhixing custom chat background + desktop pet (2026-12-28)
// Added for the self-signed Minis Zhixing build: user-picked chat
// background (blur/dim) and an in-app Nox sticker pet (drag, tap for
// expression + phrase, adjustable size, hideable). All state is local:
// UserDefaults for settings, Documents for the background image file.

#if os(iOS)
final class ZhixingAppearanceStore: ObservableObject {
    static let shared = ZhixingAppearanceStore()
    private let defaults = UserDefaults.standard

    @Published var backgroundImage: UIImage? {
        didSet { objectWillChange.send() }
    }
    @Published var backgroundBlur: Double {
        didSet { defaults.set(backgroundBlur, forKey: "zhixing.bg.blur") }
    }
    @Published var backgroundDim: Double {
        didSet { defaults.set(backgroundDim, forKey: "zhixing.bg.dim") }
    }
    @Published var petEnabled: Bool {
        didSet { defaults.set(petEnabled, forKey: "zhixing.pet.enabled") }
    }
    @Published var petSize: Double {
        didSet { defaults.set(petSize, forKey: "zhixing.pet.size") }
    }
    @Published var petX: Double {
        didSet { defaults.set(petX, forKey: "zhixing.pet.x") }
    }
    @Published var petY: Double {
        didSet { defaults.set(petY, forKey: "zhixing.pet.y") }
    }

    private var backgroundURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("zhixing-chat-background.jpg")
    }

    private init() {
        backgroundBlur = defaults.object(forKey: "zhixing.bg.blur") as? Double ?? 6
        backgroundDim = defaults.object(forKey: "zhixing.bg.dim") as? Double ?? 0.25
        petEnabled = defaults.object(forKey: "zhixing.pet.enabled") as? Bool ?? true
        petSize = defaults.object(forKey: "zhixing.pet.size") as? Double ?? 84
        petX = defaults.object(forKey: "zhixing.pet.x") as? Double ?? 0.84
        petY = defaults.object(forKey: "zhixing.pet.y") as? Double ?? 0.68
        if let data = try? Data(contentsOf: backgroundURL) {
            backgroundImage = UIImage(data: data)
        }
    }

    func setBackground(_ image: UIImage) {
        let maxSide: CGFloat = 1600
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        if let data = resized.jpegData(compressionQuality: 0.82) {
            try? data.write(to: backgroundURL, options: .atomic)
            backgroundImage = UIImage(data: data)
        }
    }

    func clearBackground() {
        try? FileManager.default.removeItem(at: backgroundURL)
        backgroundImage = nil
    }
}

struct ZhixingChatBackgroundView: View {
    @ObservedObject private var store = ZhixingAppearanceStore.shared
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        GeometryReader { geo in
            if let image = store.backgroundImage {
                // Dark mode: auto extra dim so white chat text stays readable
                // over bright photos. Manual dim slider still adds on top.
                let autoDim = colorScheme == .dark ? 0.55 : 0.0
                let effectiveDim = min(0.85, autoDim + store.backgroundDim * (colorScheme == .dark ? 0.5 : 1.0))
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .blur(radius: store.backgroundBlur)
                    .overlay(Color.black.opacity(effectiveDim))
                    .clipped()
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct ZhixingDesktopPetView: View {
    @ObservedObject private var store = ZhixingAppearanceStore.shared
    // Frames: 0 idle, 1 blink, 2 wave, 3 jump, 4 yawn, 5 laugh
    @State private var frame = 0
    @State private var phrase: String?
    @State private var hop: CGFloat = 0
    @State private var squash: CGFloat = 1
    @State private var breathing = false
    @State private var dragOffset: CGSize = .zero
    @State private var dragging = false
    @State private var keyboardHeight: CGFloat = 0
    @State private var tickCount = 0

    private static let phrases = ["哈哈哈", "老大我在", "别熬太晚", "续命成功", "摸鱼被抓", "晚安啦"]
    private static let images: [UIImage] = ZhixingPetImages.base64.compactMap {
        Data(base64Encoded: $0).flatMap(UIImage.init(data:))
    }
    private let ticker = Timer.publish(every: 0.9, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            if store.petEnabled, Self.images.count >= 6 {
                let size = CGFloat(store.petSize)
                let height = size * 1.34
                let baseX = min(max(geo.size.width * store.petX, size / 2 + 4), geo.size.width - size / 2 - 4)
                let maxY = max(height / 2 + 4, geo.size.height - keyboardHeight - height / 2 - 96)
                let baseY = min(max(geo.size.height * store.petY, height / 2 + 4), maxY)
                VStack(spacing: 2) {
                    if let phrase {
                        Text(phrase)
                            .font(.caption.bold())
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .transition(.scale.combined(with: .opacity))
                    }
                    Image(uiImage: Self.images[frame])
                        .resizable().scaledToFit()
                        .frame(width: size, height: height)
                        .shadow(color: .black.opacity(0.25), radius: 5, y: 3)
                        .scaleEffect(x: squash, y: (breathing ? 1.02 : 0.99) * (2 - squash), anchor: .bottom)
                        .offset(y: hop)
                        .rotationEffect(.degrees(dragging ? Double(dragOffset.width) * 0.04 : 0))
                }
                .position(x: baseX + dragOffset.width, y: baseY + dragOffset.height)
                .gesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { dragging = true; dragOffset = $0.translation }
                        .onEnded { value in
                            dragging = false
                            store.petX = Double(min(max((baseX + value.translation.width) / geo.size.width, 0.05), 0.95))
                            store.petY = Double(min(max((baseY + value.translation.height) / geo.size.height, 0.05), 0.92))
                            dragOffset = .zero
                            land()
                        }
                )
                .onTapGesture { playJump() }
                .onLongPressGesture { store.petEnabled = false }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { breathing = true }
        }
        .onReceive(ticker) { _ in
            guard !dragging else { return }
            tickCount += 1
            // Blink cycle, occasional wave / yawn
            if frame == 1 {
                frame = 0
            } else if frame == 0 {
                if tickCount % 4 == 3 {
                    frame = 1
                } else if tickCount % 23 == 11 {
                    frame = 2
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { if frame == 2 { frame = 0 } }
                } else if tickCount % 31 == 20 {
                    frame = 4
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { if frame == 4 { frame = 0 } }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                keyboardHeight = max(0, UIScreen.main.bounds.height - frame.origin.y)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
    }

    private func playJump() {
        frame = 3
        withAnimation(.spring(response: 0.22, dampingFraction: 0.6)) { hop = -34; squash = 0.94 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            frame = 5
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { hop = 0 }
            land()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { if frame == 5 { frame = 0 } }
        withAnimation { phrase = Self.phrases.randomElement() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { phrase = nil }
        }
    }

    private func land() {
        withAnimation(.spring(response: 0.16, dampingFraction: 0.45)) { squash = 1.1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.55)) { squash = 1 }
        }
    }
}

enum ZhixingPetImages {
    // Q-version Nox frames in black tights + heels (idle/blink/wave/jump/yawn/laugh), transparent PNG
    static let base64: [String] = [
        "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"
    ]
}

struct ZhixingAppearanceExtrasSection: View {
    @ObservedObject private var store = ZhixingAppearanceStore.shared
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        Section {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label(store.backgroundImage == nil ? "选择聊天背景" : "更换聊天背景", systemImage: "photo.on.rectangle")
            }
            .onChange(of: pickerItem) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        await MainActor.run { store.setBackground(image) }
                    }
                }
            }
            if store.backgroundImage != nil {
                VStack(alignment: .leading) {
                    Text("背景模糊")
                    Slider(value: $store.backgroundBlur, in: 0...24)
                }
                VStack(alignment: .leading) {
                    Text("背景变暗")
                    Slider(value: $store.backgroundDim, in: 0...0.7)
                }
                Button("清除聊天背景", role: .destructive) { store.clearBackground() }
            }
        } header: {
            Text("聊天背景")
        } footer: {
            Text("选一张照片当聊天背景，模糊和变暗调到字看得清为止。")
        }

        Section {
            Toggle("Nox 桌宠", isOn: $store.petEnabled)
            if store.petEnabled {
                VStack(alignment: .leading) {
                    Text("桌宠大小")
                    Slider(value: $store.petSize, in: 48...160)
                }
            }
        } header: {
            Text("桌宠")
        } footer: {
            Text("聊天页里飘着的小 Nox：拖动换位置，点它换表情，长按藏起来，在这里重新打开。")
        }
    }
}
#endif
