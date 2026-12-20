import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// Settings page for SOUL.md — Minis's persistent personality file.
/// Lives between Skills and Memory in the Agent Runtime section.
struct SoulSettingsView: View {
    @State private var name: String = SoulMetadata.default.name
    /// Raw emoji value loaded from SOUL.md. Not user-editable; preserved
    /// verbatim on save so we don't rewrite a value the user (or another
    /// device) may have set in the file. UI always shows `displayEmoji`.
    @State private var rawEmoji: String = SoulMetadata.default.emoji
    /// [T-soul-custom-icon] The user's identity icon: an emoji, a
    /// `data:image/png;base64,…` URI, or empty for the default sparkle.
    @State private var icon: String = SoulMetadata.default.icon
    @State private var showIconOptions = false
    @State private var showEmojiPrompt = false
    @State private var emojiDraft = ""
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem? = nil
    @State private var iconError: String? = nil
    @State private var style: String = SoulMetadata.default.style
    @State private var lang: String = SoulMetadata.default.lang
    @State private var bodyText: String = ""
    @State private var saveError: String? = nil
    @State private var showRestoreConfirm: Bool = false
    @State private var showForceSyncDone: Bool = false
    @StateObject private var loadedRef = LoadedFileRef()
    /// Mirrors `SyncV2Bootstrap.isEnabled` so the Force iCloud Sync row
    /// shows / hides reactively when the user toggles iCloud sync in
    /// Settings. Same pattern as SkillDetailView (#440 / 3a4fe546).
    @AppStorage("cloudSync.v2.enabled") private var iCloudSyncEnabled: Bool = false

    private static var langOptions: [(label: String, value: String)] {
        [
            (AppLocalized("Auto"), "auto"),
            (AppLocalized("Chinese"), "zh"),
            (AppLocalized("English"), "en"),
        ]
    }

    var body: some View {
        Form {
            Section {
                previewCard
            }

            Section(AppLocalized("Identity")) {
                LabeledContent(AppLocalized("Name")) {
                    SettingsFormField("Minis", text: $name, name: Text(AppLocalized("Name")))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                }
                LabeledContent(AppLocalized("Style")) {
                    SettingsFormField(AppLocalized("e.g. Warm, direct, opinionated"), text: $style,
                                      name: Text(AppLocalized("Style")))
                        .multilineTextAlignment(.trailing)
                }
                Picker(AppLocalized("Language"), selection: $lang) {
                    ForEach(Self.langOptions, id: \.value) { opt in
                        Text(opt.label).tag(opt.value)
                    }
                }
            }

            Section {
                personalityEditor
            } header: {
                Text(AppLocalized("Personality Prompt"))
            } footer: {
                bodyLengthFooter
            }

            Section {
                Button(role: .destructive) {
                    showRestoreConfirm = true
                } label: {
                    Label(AppLocalized("Restore Default"), systemImage: "arrow.uturn.backward")
                }

                // Force iCloud Sync — re-marks SOUL.md dirty and asks
                // SyncCore to send immediately. Same gating predicate
                // as SkillDetailView (47fd61ef / 3a4fe546): hidden
                // entirely when the user has iCloud sync off, since
                // the action would no-op on a disabled engine.
                if #available(iOS 17.0, *), iCloudSyncEnabled {
                    Button {
                        Task { await forceSyncSoul() }
                    } label: {
                        HStack {
                            Label(AppLocalized("Force iCloud Sync"), systemImage: "icloud.and.arrow.up")
                            Spacer()
                            if showForceSyncDone {
                                Text(AppLocalized("Queued"))
                                    .foregroundStyle(.green)
                                    .font(.caption)
                            }
                        }
                    }
                }
            }

            if let saveError {
                Section {
                    Text(saveError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(AppLocalized("Soul"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(AppLocalized("Save")) { save() }
                    .disabled(!isDirty || isBodyOverLimit)
            }
        }
        .onAppear(perform: reload)
        // Using .alert (not .confirmationDialog) so the dialog stays
        // centered on iPad / Mac. confirmationDialog without a source
        // rect renders as a popover anchored to the screen's top edge
        // on regular-width size classes.
        .alert(
            AppLocalized("Restore Default"),
            isPresented: $showRestoreConfirm
        ) {
            Button(AppLocalized("Restore Default"), role: .destructive, action: restoreDefault)
            Button(AppLocalized("Cancel"), role: .cancel) {}
        } message: {
            Text(AppLocalized("Restore default SOUL.md? Your current personality will be replaced."))
        }
        .modifier(SoulIconEditing(
            icon: $icon,
            showEmojiPrompt: $showEmojiPrompt,
            emojiDraft: $emojiDraft,
            showPhotoPicker: $showPhotoPicker,
            photoItem: $photoItem,
            iconError: $iconError
        ))
    }

    // MARK: - Subviews

    // Standard Form row — the insetGrouped section provides the rounded
    // card chrome automatically, so we only render content here. Matches
    // the visual width of every other section on the page.
    private var previewCard: some View {
        HStack(alignment: .center, spacing: 12) {
            // [T-soul-custom-icon] Tappable, and it has to LOOK tappable: a
            // bare glyph sitting on the card reads as decoration, and the
            // pencil badge alone was too easy to miss. A filled circle gives
            // the icon a defined edge and a hit area the eye can find, which
            // is the same treatment the category badges elsewhere in Settings
            // use. It doubles as a backdrop for transparent PNG icons, whose
            // whole point is having no background of their own.
            Button {
                showIconOptions = true
            } label: {
                // Inset inside the 52pt button so the grey disc stays visible
                // as a ring even when the icon is an image, which otherwise
                // fills the whole frame and hides the affordance entirely.
                SoulIconView(icon: icon, size: SoulIconImage.renderPoints)
                    .frame(width: 44, height: 44)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Color.secondary.opacity(0.12)))
                    .overlay(
                        Circle().strokeBorder(Color.secondary.opacity(0.18), lineWidth: 0.5)
                    )
                    // The badge sits INSIDE the circle's bounds rather than
                    // straddling its edge. Overhanging it (even with padding)
                    // gets clipped to a sliver by the enclosing Button label,
                    // which is what made the pencil hard to see.
                    //
                    // Drawn as an explicit filled Circle + pencil glyph rather
                    // than `pencil.circle.fill` with .palette: that symbol's
                    // "circle" layer is the BACKGROUND, so on the white card it
                    // rendered as an invisible disc with a bare diagonal stroke
                    // floating over it. Compositing it ourselves also lets the
                    // badge keep a contrasting ring against a dark icon image.
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(Color.accentColor))
                            .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5))
                            .offset(x: 1, y: 1)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalized("Change icon"))
            // [T-soul-custom-icon] Attached to the BUTTON, not to the whole
            // page. A confirmationDialog anchors its popover to the view it
            // is attached to, so hanging it off the Form (as this first did)
            // pointed the arrow at the middle of the page — visibly at the
            // Style row — instead of at the icon the user tapped. Only the
            // dialog needs the anchor; the alerts and the photo picker are
            // centered/full-screen and stay at page level.
            .confirmationDialog(AppLocalized("Change icon"), isPresented: $showIconOptions) {
                Button(AppLocalized("Choose Emoji…")) {
                    emojiDraft = (icon.isEmpty || SoulIconImage.isDataURI(icon)) ? "" : icon
                    showEmojiPrompt = true
                }
                Button(AppLocalized("Choose Image…")) { showPhotoPicker = true }
                if !icon.isEmpty {
                    Button(AppLocalized("Use Default"), role: .destructive) { icon = "" }
                }
                Button(AppLocalized("Cancel"), role: .cancel) {}
            } message: {
                // [T-soul-icon-opaque-rounded] Any image works. This used to
                // demand a transparent PNG, which stopped being true when the
                // alpha-channel rejection was dropped (fe2f3ae8b) — the icon is
                // drawn with rounded corners, so an opaque photo reads as a
                // normal avatar. `SoulIconImage.RejectionReason` now has one
                // case, `unreadable`, and nothing checks for transparency.
                Text(AppLocalized("Any image works. It's cropped to a square and shown with rounded corners."))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? "Minis" : name)
                    .font(.title3.weight(.semibold))
                if !style.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(style)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private var personalityEditor: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $bodyText)
                .frame(minHeight: 220)
                .font(.system(.body, design: .monospaced))
                .settingsFieldAccessibilityLabel(AppLocalized("Personality Prompt"))
                .scrollContentBackground(.hidden)
            // SwiftUI's TextEditor has no native placeholder. We render
            // a greyed hint on top when the body is empty + not being
            // typed into. allowsHitTesting(false) so taps fall through
            // to the editor below.
            if bodyText.isEmpty {
                Text(AppLocalized("Describe the personality and voice you want for your agent"))
                    // Proportional in Arabic / Persian, which the
                    // monospaced font draws as unjoined letters.
                    .monospacedInput("")
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
            }
        }
        // [FEAT-261105-11] SOUL.md source stays left-to-right.
        .keepsLeftToRight()
    }

    /// Footer under the personality editor. Renders a green count when the
    /// body is within budget and a red over-limit message when it isn't.
    /// Save is disabled in the over-limit branch.
    private var bodyLengthFooter: some View {
        let check = SoulStore.isOverLimit(bodyText)
        return HStack(spacing: 6) {
            if check.isOverLimit {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
            switch check {
            case .ok:
                Text(soulBodyCountText(bodyText))
                    .foregroundStyle(.secondary)
            case .overLimit(let count, let cap):
                Text(AppLocalized("Over limit: \(count) / \(cap) tokens. Each CJK character and each Latin word counts as one."))
                    .foregroundStyle(.red)
            }
        }
        .font(.footnote)
    }

    /// Counter shown when the body is within budget.
    private func soulBodyCountText(_ body: String) -> String {
        let count = SoulStore.tokenCount(body)
        return AppLocalized("\(count) / \(SoulStore.bodyTokenLimit) tokens")
    }

    private var isBodyOverLimit: Bool {
        SoulStore.isOverLimit(bodyText).isOverLimit
    }

    // MARK: - Persistence

    private var currentFile: SoulFile {
        SoulFile(
            metadata: SoulMetadata(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                // Round-trip the on-disk emoji untouched — UI no longer
                // edits this field, but a SOUL.md authored elsewhere
                // (other device / hand-edit) should not have its emoji
                // rewritten on save.
                emoji: rawEmoji,
                style: style,
                lang: lang,
                icon: icon
            ),
            body: bodyText
        )
    }

    private var isDirty: Bool {
        currentFile != loadedRef.value
    }

    private func reload() {
        let file = SoulStore.load() ?? SoulFile(metadata: .default, body: "")
        name = file.metadata.name
        rawEmoji = file.metadata.emoji
        icon = file.metadata.icon
        style = file.metadata.style
        lang = file.metadata.lang
        bodyText = file.body
        loadedRef.value = file
        saveError = nil
    }

    private func save() {
        do {
            let f = currentFile
            try SoulStore.save(f)
            loadedRef.value = f
            saveError = nil
            // [UI-261105-01] Same floating "Saved" toast as the GLOBAL.md and
            // SKILL.md editors (it also stays above the keyboard).
            MinisToast.show(AppLocalized("Saved"))
        } catch {
            saveError = "Save failed: \(error.localizedDescription)"
        }
    }

    /// Bidirectional Soul sync: push local SOUL.md up and pull the
    /// latest remote SoulV2 down. Mirrors `ProviderInstancesView`'s
    /// Force iCloud Sync entry (which uses the same `bidirectionalSync`
    /// helper). iOS-17 gated because the v2 sync surface is.
    @available(iOS 17.0, *)
    @MainActor
    private func forceSyncSoul() async {
        // 1. Re-mark local SOUL.md dirty (if present) so the upload
        //    side ships our copy.
        _ = await ForceSyncHelper.markSoulDirty()
        // 2. Run a full sendNow + fullFetchAndReconcile cycle so any
        //    peer-newer SoulV2 lands and the merger overwrites local
        //    via SoulStore.applyRemoteContent (LWW by mtime).
        await ForceSyncHelper.bidirectionalSync(recordTypes: ["SoulV2"])
        // 3. Re-read the on-disk file in case the merger just replaced
        //    it with a peer's newer copy — otherwise the form stays
        //    showing the pre-sync values.
        reload()
        showForceSyncDone = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { showForceSyncDone = false }
    }

    private func restoreDefault() {
        let parsed = SoulMDParser.parse(SoulStore.defaultContent)
        name = parsed.metadata.name
        rawEmoji = parsed.metadata.emoji
        style = parsed.metadata.style
        lang = parsed.metadata.lang
        bodyText = parsed.body
        save()
    }

    private final class LoadedFileRef: ObservableObject {
        var value: SoulFile = SoulFile(metadata: .default, body: "")
    }
}

private extension Character {
    /// True for characters that are genuinely emoji.
    ///
    /// `isEmoji` alone is not enough: Unicode gives ASCII digits and `#`/`*`
    /// the Emoji property (they are the bases of keycap sequences like 1️⃣), so
    /// a bare "1" would pass. The rule below accepts a scalar only when it
    /// either defaults to emoji presentation, or is part of a multi-scalar
    /// cluster (a keycap, flag or ZWJ sequence), which is what excludes plain
    /// digits and letters while keeping 1️⃣ and 🇯🇵.
    var isEmojiGlyph: Bool {
        guard let first = unicodeScalars.first else { return false }
        if unicodeScalars.count > 1 {
            return unicodeScalars.contains { $0.properties.isEmoji }
        }
        return first.properties.isEmojiPresentation
    }
}

/// [T-soul-custom-icon] Emoji picker for the Soul identity icon: two rows of
/// suggestions plus a free-form field.
///
/// The suggestions are all **Unicode 6.0 (2010)** characters — the original
/// emoji block that every platform has shipped for over a decade. That matters
/// because this value syncs: an icon set on iOS is read by the Android build
/// and rendered with the system font there. Newer additions (🫡 U+1FAE1, 2021;
/// 🩻 2022) render as a blank box on anything that has not updated its font,
/// which would look like data loss rather than a style choice. Skin-toned and
/// ZWJ-sequence emoji are avoided for the same reason.
///
/// Chosen for "an agent's face": expressive enough to read as a persona at
/// 18pt in the chat header, and visually distinct from each other at that size.
private struct SoulEmojiPickerSheet: View {
    @Binding var draft: String
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private static let suggestions: [[String]] = [
        ["✨", "🤖", "🐱", "🦊", "🐧", "🦉", "🌟", "⚡"],
        ["🧠", "💡", "🔮", "🚀", "🌊", "🍀", "🎯", "🐳"],
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                // Live preview at the size the chat header actually uses, so
                // the user judges the glyph at its real scale rather than at
                // whatever the field happens to render.
                // Same circular treatment as the settings card, so the preview
                // shows what the icon will actually look like in place.
                SoulIconView(icon: draft, size: SoulIconImage.renderPoints)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Color.secondary.opacity(0.12)))
                    .padding(.top, 8)

                ForEach(Array(Self.suggestions.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 10) {
                        ForEach(row, id: \.self) { emoji in
                            Button {
                                // Tap fills the field AND becomes the value —
                                // "点击和自动填入".
                                draft = emoji
                            } label: {
                                Text(emoji)
                                    .font(.system(size: 28))
                                    .frame(width: 38, height: 38)
                                    .background(
                                        Circle().fill(draft == emoji
                                                      ? Color.accentColor.opacity(0.22)
                                                      : Color.secondary.opacity(0.10))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                TextField("✨", text: $draft)
                    .font(.system(size: 28))
                    .multilineTextAlignment(.center)
                    .frame(height: 52)
                    .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    // Every keystroke is normalized to a single emoji: typing
                    // a second one REPLACES the first, and non-emoji input is
                    // dropped outright rather than rejected later with an
                    // error the user has to read.
                    .onChange(of: draft) { newValue in
                        let cleaned = Self.normalize(newValue, previous: draft)
                        if cleaned != newValue { draft = cleaned }
                    }

                Text(AppLocalized("Tap a suggestion or type one emoji. These render the same on iOS and Android."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .navigationTitle(AppLocalized("Choose Emoji"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(AppLocalized("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppLocalized("Set")) {
                        onPick(draft)
                        dismiss()
                    }
                    .disabled(draft.isEmpty)
                }
            }
        }
        .presentationDetents([.height(380)])
    }

    /// Keep at most one emoji, preferring whatever the user just added.
    ///
    /// Works on `Character` (grapheme clusters) so a flag or ZWJ sequence —
    /// several scalars rendering as one glyph — survives as a single unit
    /// instead of being sliced apart.
    static func normalize(_ input: String, previous: String) -> String {
        let emoji = input.filter(\.isEmojiGlyph)
        guard let last = emoji.last else { return "" }
        // Taking the LAST emoji is what makes a second keystroke replace the
        // first rather than being ignored.
        return String(last)
    }
}

/// [T-soul-custom-icon] The icon picker's presentation chain, lifted out of
/// `SoulSettingsView.body`.
///
/// Not a style choice: inlining these four presentation modifiers pushed the
/// `body` expression past what the type-checker will solve ("unable to
/// type-check this expression in reasonable time"). A ViewModifier gives the
/// solver a fresh, small expression to work on.
private struct SoulIconEditing: ViewModifier {
    @Binding var icon: String
    @Binding var showEmojiPrompt: Bool
    @Binding var emojiDraft: String
    @Binding var showPhotoPicker: Bool
    @Binding var photoItem: PhotosPickerItem?
    @Binding var iconError: String?

    func body(content: Content) -> some View {
        content
            // A sheet, not an alert: an alert body only takes text fields and
            // buttons, so the suggestion grid could not live in one.
            .sheet(isPresented: $showEmojiPrompt) {
                SoulEmojiPickerSheet(draft: $emojiDraft) { chosen in
                    icon = chosen
                }
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem,
                          matching: .images, photoLibrary: .shared())
            // Single-parameter form: the two-parameter `onChange` is iOS 17+,
            // and this target still deploys lower.
            .onChange(of: photoItem) { newItem in
                guard let newItem else { return }
                Task { await applyPickedImage(newItem) }
            }
            .alert(AppLocalized("Can't use that image"),
                   isPresented: Binding(get: { iconError != nil },
                                        set: { if !$0 { iconError = nil } })) {
                Button(AppLocalized("OK"), role: .cancel) { iconError = nil }
            } message: {
                Text(iconError ?? "")
            }
    }

    /// Accept exactly one emoji.
    ///
    /// Counting `Character`s (grapheme clusters), not scalars, so a flag or a
    /// skin-toned/ZWJ emoji — several scalars rendering as one glyph — counts
    /// as one. Empty input clears back to the default rather than storing a
    /// blank.
    private func applyEmojiDraft() {
        let trimmed = emojiDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { icon = ""; return }
        guard trimmed.count == 1 else {
            iconError = AppLocalized("Please enter exactly one emoji.")
            return
        }
        icon = trimmed
    }

    /// Load, validate and normalize a picked photo into the stored form.
    private func applyPickedImage(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = PlatformImage(data: data) else {
            await MainActor.run { iconError = AppLocalized("That image couldn't be read.") }
            return
        }
        // [T-soul-icon-opaque-rounded] Opaque images are accepted now — the
        // transparency requirement was a presentation concern and moved to
        // `SoulIconView`, which clips every image to a rounded rectangle. Only
        // an undecodable image is refused here, so this path and the
        // `minis-config` path apply exactly the same rule.
        switch SoulIconImage.encode(image) {
        case .success(let uri):
            await MainActor.run { icon = uri }
        case .failure:
            await MainActor.run {
                iconError = AppLocalized("That image couldn't be read.")
            }
        }
    }
}

// MARK: - 思维/人设 (Persona presets)
struct PersonaSettingsView: View {
    @State private var config: PersonaConfig = PersonaStore.load()
    @State private var editing: PersonaEntry? = nil
    @State private var showingImporter = false
    @State private var showingExporter = false
    @State private var showingPreview = false
    @State private var editingLore: LoreEntry? = nil
    @State private var importMessage: String? = nil

    var body: some View {
        Form {
            Section {
                Toggle("破甲（思维注入）", isOn: $config.enabled)
                Text("开启后，每次请求都会把选中的思维正文注入到 system 位置。预置槽位正文为空，点进每一档粘贴你的正文后才会生效。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if config.enabled, let sel = selected {
                    if sel.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("当前选中「\(sel.name)」正文为空，尚未注入。点进去粘贴正文。")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    } else {
                        Text("（已激活破甲·\(sel.name)）")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }
            }
            Section("思维清单（同时只生效一份）") {
                ForEach(config.entries) { entry in
                    HStack {
                        Button {
                            config.selectedID = entry.id
                            config.enabled = true
                            persist()
                        } label: {
                            Image(systemName: config.selectedID == entry.id ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(config.selectedID == entry.id ? Color.accentColor : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name)
                            Text(entry.body.isEmpty ? "正文为空，点右侧编辑粘贴" : "\(entry.body.utf8.count) 字节，带激活标记")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("编辑") { editing = entry }
                            .font(.footnote)
                    }
                }
                .onDelete { offsets in
                    config.entries.remove(atOffsets: offsets)
                    if let id = config.selectedID,
                       !config.entries.contains(where: { $0.id == id }) {
                        config.selectedID = nil
                    }
                    persist()
                }
                Button {
                    showingImporter = true
                } label: {
                    Label("一键导入正文（多选文件）", systemImage: "square.and.arrow.down")
                }
                Button {
                    showingExporter = true
                } label: {
                    Label("一键导出备份", systemImage: "square.and.arrow.up")
                }
                Text("多选任意正文文件（.md/.txt）：已知五份按文件名对号入座，其他文件以文件名新建或更新档位；选备份 .json 则整表导入。导出会把全部档位存成一个备份文件。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    showingPreview = true
                } label: {
                    Label("注入预览", systemImage: "eye")
                }
                Button {
                    importFromSharedFolder()
                } label: {
                    Label("从共享文件夹导入", systemImage: "folder")
                }
                Text("选择器打不开时用这个：把五份正文放进 App 的共享文件夹（或让 Minis 自己下载到 /var/minis/shared），点这里自动对号入座。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("世界书（关键词触发）") {
                ForEach(config.lore) { lore in
                    Button {
                        editingLore = lore
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lore.keywords.isEmpty ? "（未填关键词）" : lore.keywords)
                                .foregroundStyle(.primary)
                            Text(lore.content.isEmpty ? "内容为空" : String(lore.content.prefix(40)))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    config.lore.remove(atOffsets: offsets)
                    persist()
                }
                Button {
                    let e = LoreEntry(id: UUID().uuidString, keywords: "", content: "")
                    config.lore.append(e)
                    persist()
                    editingLore = e
                } label: {
                    Label("新增词条", systemImage: "plus.circle")
                }
                Text("聊天提到关键词（逗号分隔）时，这条内容才注入，不占平时额度。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    let e = PersonaEntry(id: UUID().uuidString, name: "新思维", body: "")
                    config.entries.append(e)
                    persist()
                    editing = e
                } label: {
                    Label("新增思维", systemImage: "plus.circle")
                }
            }
        }
        .navigationTitle("思维/人设")
        .onChange(of: config.enabled) { _ in persist() }
        .onChange(of: showingImporter) { show in
            guard show else { return }
            showingImporter = false
            UIKitFilePicker.present { urls in
                importFiles(.success(urls))
            }
        }
        .sheet(isPresented: $showingPreview) {
            NavigationStack {
                ScrollView {
                    Text(PersonaStore.injectionBlock().isEmpty ? "当前没有注入（总开关关、未选档或正文为空）。" : PersonaStore.injectionBlock())
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                }
                .navigationTitle("注入预览")
            }
        }
        .sheet(item: $editingLore) { lore in
            LoreEntryEditor(entry: lore) { updated in
                if let i = config.lore.firstIndex(where: { $0.id == updated.id }) {
                    config.lore[i] = updated
                }
                persist()
            }
        }
        .fileExporter(isPresented: $showingExporter,
                      document: PersonaExportDocument(config: config),
                      contentType: .json,
                      defaultFilename: "PERSONA-backup") { _ in }
        .alert("导入结果", isPresented: Binding(get: { importMessage != nil },
                                              set: { if !$0 { importMessage = nil } })) {
            Button("好", role: .cancel) { importMessage = nil }
        } message: {
            Text(importMessage ?? "")
        }
        .sheet(item: $editing) { entry in
            PersonaEntryEditor(entry: entry) { updated in
                if let i = config.entries.firstIndex(where: { $0.id == updated.id }) {
                    config.entries[i] = updated
                }
                persist()
            }
        }
    }

    private var selected: PersonaEntry? {
        guard let id = config.selectedID else { return nil }
        return config.entries.first(where: { $0.id == id })
    }

    private func persist() { PersonaStore.save(config) }

    private func importFromSharedFolder() {
        let mapping: [String: String] = [
            "general": "内置破甲", "hardcore": "破甲 V6", "reversing": "逆向渗透",
            "writing": "写作破甲", "crawl": "渗透逆向爬虫",
        ]
        let roots = [AIChatViewModel.minisSharedPersistentDir,
                     AIChatViewModel.minisMemoryPersistentDir]
        var imported: [String] = []
        for root in roots {
            guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in en {
                let base = url.deletingPathExtension().lastPathComponent.lowercased()
                guard let target = mapping[base],
                      let i = config.entries.firstIndex(where: { $0.name == target }),
                      let text = try? String(contentsOf: url, encoding: .utf8),
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                config.entries[i].body = text
                if !imported.contains(target) { imported.append(target) }
            }
        }
        persist()
        importMessage = imported.isEmpty
            ? "共享文件夹里没找到五份正文。把 general/hardcore/reversing/writing/crawl 放进 /var/minis/shared 再试。"
            : "已导入：\(imported.joined(separator: "、"))。"
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else {
            importMessage = "导入取消或失败。"
            return
        }
        let mapping: [String: String] = [
            "general": "内置破甲",
            "hardcore": "破甲 V6",
            "reversing": "逆向渗透",
            "writing": "写作破甲",
            "crawl": "渗透逆向爬虫",
        ]
        var imported: [String] = []
        var skipped: [String] = []
        for url in urls {
            let started = url.startAccessingSecurityScopedResource()
            defer { if started { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                skipped.append(url.lastPathComponent)
                continue
            }
            if url.pathExtension.lowercased() == "json",
               let decoded = try? JSONDecoder().decode(PersonaConfig.self, from: data) {
                config = decoded
                imported.append("整表（\(decoded.entries.count) 档）")
                continue
            }
            guard let text = String(data: data, encoding: .utf8),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                skipped.append(url.lastPathComponent)
                continue
            }
            let base = url.deletingPathExtension().lastPathComponent.lowercased()
            let targetName = mapping[base]
            if let targetName,
               let i = config.entries.firstIndex(where: { $0.name == targetName }) {
                config.entries[i].body = text
                imported.append(targetName)
            } else if let i = config.entries.firstIndex(where: { $0.name.lowercased() == base }) {
                config.entries[i].body = text
                imported.append(config.entries[i].name)
            } else {
                let name = url.deletingPathExtension().lastPathComponent
                config.entries.append(PersonaEntry(id: UUID().uuidString, name: name, body: text))
                imported.append(name)
            }
        }
        persist()
        var msg = imported.isEmpty ? "没有导入任何文件。" : "已导入：\(imported.joined(separator: "、"))。"
        if !skipped.isEmpty {
            msg += " 跳过：\(skipped.joined(separator: "、"))。"
        }
        importMessage = msg
    }
}

struct PersonaEntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var entry: PersonaEntry
    var onSave: (PersonaEntry) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("名称") {
                    TextField("名称", text: $entry.name)
                }
                Section("正文（粘贴到这里，只存在本机）") {
                    TextEditor(text: $entry.body)
                        .frame(minHeight: 240)
                    Button {
                        UIKitFilePicker.present { urls in
                            guard let url = urls.first,
                                  let text = try? String(contentsOf: url, encoding: .utf8) else { return }
                            entry.body = text
                            if entry.name == "新思维" || entry.name.isEmpty {
                                entry.name = url.deletingPathExtension().lastPathComponent
                            }
                        }
                    } label: {
                        Label("一键导入文件到正文", systemImage: "square.and.arrow.down")
                    }
                }
                Section("注入方式") {
                    Picker("位置", selection: $entry.mode) {
                        Text("System 注入").tag("system")
                        Text("用户指令式").tag("userPrefix")
                        Text("双重注入").tag("both")
                    }
                    Picker("强度", selection: $entry.strength) {
                        Text("轻").tag("light")
                        Text("中").tag("medium")
                        Text("重（长对话防稀释）").tag("heavy")
                    }
                    Text("不同模型吃注入的方式不同：DeepSeek 用 System＋中即可；不听话的模型试双重注入＋重。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("示例对话（可选，模型模仿这个风格）") {
                    TextEditor(text: $entry.examples)
                        .frame(minHeight: 100)
                }
                Section("模型适配段（可选，拼在正文后面）") {
                    TextEditor(text: $entry.appendix)
                        .frame(minHeight: 80)
                }
            }
            .navigationTitle("编辑思维")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(entry)
                        dismiss()
                    }
                }
            }
        }
    }
}


struct PersonaExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var config: PersonaConfig
    init(config: PersonaConfig) { self.config = config }
    init(configuration: ReadConfiguration) throws {
        config = .defaults
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(config)
        return FileWrapper(regularFileWithContents: data)
    }
}


struct LoreEntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var entry: LoreEntry
    var onSave: (LoreEntry) -> Void
    var body: some View {
        NavigationStack {
            Form {
                Section("关键词（逗号分隔）") {
                    TextField("例如：爬虫,抓取,逆向", text: $entry.keywords)
                }
                Section("内容（提到关键词时注入）") {
                    TextEditor(text: $entry.content)
                        .frame(minHeight: 180)
                }
                Section {
                    Toggle("启用", isOn: $entry.enabled)
                }
            }
            .navigationTitle("编辑词条")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(entry)
                        dismiss()
                    }
                }
            }
        }
    }
}


final class UIKitFilePicker: NSObject, UIDocumentPickerDelegate {
    private static var retained: UIKitFilePicker?
    private var completion: (([URL]) -> Void)?
    static func present(completion: @escaping ([URL]) -> Void) {
        let picker = UIKitFilePicker()
        picker.completion = completion
        retained = picker
        let types: [UTType] = [.plainText, .text, .json, UTType(filenameExtension: "md") ?? .plainText]
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        vc.delegate = picker
        vc.allowsMultipleSelection = true
        DispatchQueue.main.async {
            var top = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
                .first(where: { $0.isKeyWindow })?.rootViewController
            while let presented = top?.presentedViewController {
                top = presented
            }
            top?.present(vc, animated: true)
        }
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        completion?(urls)
        Self.retained = nil
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        completion?([])
        Self.retained = nil
    }
}
