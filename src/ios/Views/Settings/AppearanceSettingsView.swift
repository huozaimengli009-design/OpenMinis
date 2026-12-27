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
    var body: some View {
        GeometryReader { geo in
            if let image = store.backgroundImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .blur(radius: store.backgroundBlur)
                    .overlay(Color.black.opacity(store.backgroundDim))
                    .clipped()
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct ZhixingDesktopPetView: View {
    @ObservedObject private var store = ZhixingAppearanceStore.shared
    @State private var expression = 0
    @State private var phrase: String?
    @State private var bounce: CGFloat = 1
    @State private var breathing = false
    @State private var dragOffset: CGSize = .zero
    @State private var keyboardHeight: CGFloat = 0

    private static let phrases = ["哈哈哈", "续命成功", "晚安啦", "老大我在", "别熬太晚", "摸鱼被抓"]
    private static let images: [UIImage] = ZhixingPetImages.base64.compactMap {
        Data(base64Encoded: $0).flatMap(UIImage.init(data:))
    }
    private let ticker = Timer.publish(every: 8, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            if store.petEnabled, !Self.images.isEmpty {
                let size = CGFloat(store.petSize)
                let baseX = min(max(geo.size.width * store.petX, size / 2 + 4), geo.size.width - size / 2 - 4)
                let maxY = max(size / 2 + 4, geo.size.height - keyboardHeight - size / 2 - 96)
                let baseY = min(max(geo.size.height * store.petY, size / 2 + 4), maxY)
                VStack(spacing: 4) {
                    if let phrase {
                        Text(phrase)
                            .font(.caption.bold())
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .transition(.scale.combined(with: .opacity))
                    }
                    Image(uiImage: Self.images[expression % Self.images.count])
                        .resizable().scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                            .stroke(Color.white.opacity(0.65), lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
                        .scaleEffect(bounce * (breathing ? 1.03 : 0.99))
                }
                .position(x: baseX + dragOffset.width, y: baseY + dragOffset.height)
                .gesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { dragOffset = $0.translation }
                        .onEnded { value in
                            store.petX = Double(min(max((baseX + value.translation.width) / geo.size.width, 0.05), 0.95))
                            store.petY = Double(min(max((baseY + value.translation.height) / geo.size.height, 0.05), 0.92))
                            dragOffset = .zero
                        }
                )
                .onTapGesture {
                    expression = (expression + 1) % Self.images.count
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.45)) { bounce = 1.16 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { bounce = 1 }
                    }
                    withAnimation { phrase = Self.phrases[expression % Self.phrases.count] }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                        withAnimation { phrase = nil }
                    }
                }
                .onLongPressGesture { store.petEnabled = false }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { breathing = true }
        }
        .onReceive(ticker) { _ in
            if Bool.random() { withAnimation { expression = Int.random(in: 0..<max(Self.images.count, 1)) } }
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
}

enum ZhixingPetImages {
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
