import SwiftUI

// MARK: - iOS 设置风格渐变圆角图标（浅色带顶部 15%→0% 白渐变；深色为深灰底 + 彩色图标）

struct SettingsIconBadge: View {
    @Environment(\.colorScheme) private var colorScheme

    let systemImage: String
    let tint: Color

    var body: some View {
        ZStack {
            if colorScheme == .dark {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.16), Color(white: 0.09)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                    )

                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            } else {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(tint)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.15), Color.white.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )

                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 29, height: 29)
    }
}

// MARK: - 子页值选择器（推送子页面，不使用 Alert/Sheet 弹窗）

struct SettingsValuePickerPage<Value: Hashable>: View {
    let title: String
    let options: [(value: Value, label: String, detail: String?)]
    @Binding var selection: Value

    init(
        title: String,
        options: [(Value, String, String?)],
        selection: Binding<Value>
    ) {
        self.title = title
        self.options = options
        _selection = selection
    }

    var body: some View {
        List {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button {
                    selection = option.value
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.label)
                                .foregroundStyle(.primary)
                            if let detail = option.detail, !detail.isEmpty {
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if selection == option.value {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                                .fontWeight(.semibold)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 带有子选项的开关二级页（顶部「启用」开关，下方子选项）

struct SettingsToggleSubpage<Content: View>: View {
    let title: String
    let toggleTitle: String
    let footer: String?
    @Binding var isEnabled: Bool
    @ViewBuilder let suboptions: () -> Content

    init(
        title: String,
        toggleTitle: String = "启用",
        footer: String? = nil,
        isEnabled: Binding<Bool>,
        @ViewBuilder suboptions: @escaping () -> Content
    ) {
        self.title = title
        self.toggleTitle = toggleTitle
        self.footer = footer
        _isEnabled = isEnabled
        self.suboptions = suboptions
    }

    var body: some View {
        Form {
            Section {
                Toggle(toggleTitle, isOn: $isEnabled)
            } footer: {
                if let footer {
                    Text(footer)
                }
            }

            if isEnabled {
                suboptions()
            }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 规则列表管理页（支持文件夹分组、双指多选、原生打勾确认、底部删除、右上角 + 推送子页添加/编辑）

struct BlockRuleListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    let kind: BlockRuleKind
    let title: String

    @State private var selection: Set<UUID> = []
    #if os(iOS)
    @State private var editMode: EditMode = .inactive
    #endif
    @State private var showNewFolderPage = false
    @State private var newFolderName = ""

    private var folders: [BlockRuleFolder] {
        services.settings.ruleFolders.filter { $0.kind == kind }
    }

    private var ungroupedRules: [BlockRuleItem] {
        let folderIDs = Set(folders.map(\.id))
        return services.settings.ruleItems.filter {
            $0.kind == kind && ($0.folderID == nil || !folderIDs.contains($0.folderID!))
        }
    }

    private func rules(in folder: BlockRuleFolder) -> [BlockRuleItem] {
        services.settings.ruleItems.filter { $0.kind == kind && $0.folderID == folder.id }
    }

    var body: some View {
        List(selection: $selection) {
            if !folders.isEmpty {
                Section("规则文件夹") {
                    ForEach(folders) { folder in
                        DisclosureGroup {
                            let items = rules(in: folder)
                            if items.isEmpty {
                                Text("文件夹为空")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(items) { rule in
                                    ruleRow(rule)
                                }
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "folder.fill")
                                    .foregroundStyle(folder.isEnabled ? Color.accentColor : .secondary)
                                Text(folder.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { folder.isEnabled },
                                    set: { services.settings.setFolderEnabled(folder.id, enabled: $0) }
                                ))
                                .labelsHidden()
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button("删除文件夹", role: .destructive) {
                                services.settings.deleteFolder(folder.id)
                            }
                        }
                    }
                }
            }

            Section(folders.isEmpty ? "屏蔽规则" : "未分组规则") {
                if ungroupedRules.isEmpty {
                    Text("点击右上角 + 添加规则")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ungroupedRules) { rule in
                        ruleRow(rule)
                    }
                }
            }

            Section {
                NavigationLink {
                    NewRuleFolderPage(kind: kind)
                } label: {
                    Label("新建规则文件夹", systemImage: "folder.badge.plus")
                }
            }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.editMode, $editMode)
        .toolbar {
            if editMode == .active {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .confirm) {
                        selection.removeAll()
                        editMode = .inactive
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Spacer()
                    Button(role: .destructive) {
                        services.settings.deleteRules(ids: selection)
                        selection.removeAll()
                        editMode = .inactive
                        uiState.showToast("已删除选中规则")
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(selection.isEmpty)
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        BlockRuleEditorPage(kind: kind, existing: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        #endif
    }

    private func ruleRow(_ rule: BlockRuleItem) -> some View {
        NavigationLink {
            BlockRuleEditorPage(kind: kind, existing: rule)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.pattern)
                        .foregroundStyle(services.settings.isRuleActive(rule) ? .primary : .secondary)
                    if rule.isRegex {
                        Text("正则表达式")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if !rule.isEnabled {
                    Text("已停用")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .tag(rule.id)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("删除", systemImage: "trash", role: .destructive) {
                services.settings.deleteRules(ids: [rule.id])
            }
        }
    }
}

/// 添加 / 编辑单条规则子页（左返回、右完成）。
struct BlockRuleEditorPage: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services

    let kind: BlockRuleKind
    let existing: BlockRuleItem?

    @State private var pattern: String
    @State private var isRegex: Bool
    @State private var isEnabled: Bool
    @State private var folderID: UUID?

    init(kind: BlockRuleKind, existing: BlockRuleItem?) {
        self.kind = kind
        self.existing = existing
        _pattern = State(initialValue: existing?.pattern ?? "")
        _isRegex = State(initialValue: existing?.isRegex ?? false)
        _isEnabled = State(initialValue: existing?.isEnabled ?? true)
        _folderID = State(initialValue: existing?.folderID)
    }

    private var availableFolders: [BlockRuleFolder] {
        services.settings.ruleFolders.filter { $0.kind == kind }
    }

    var body: some View {
        Form {
            Section("规则内容") {
                TextField("输入屏蔽关键词或用户名", text: $pattern)
                Toggle("作为正则表达式匹配", isOn: $isRegex)
                Toggle("启用该规则", isOn: $isEnabled)
            }

            if !availableFolders.isEmpty {
                Section("所属文件夹") {
                    NavigationLink {
                        SettingsValuePickerPage(
                            title: "选择文件夹",
                            options: [(UUID?.none, "未分组", nil)] + availableFolders.map { (Optional($0.id), $0.name, nil) },
                            selection: $folderID
                        )
                    } label: {
                        HStack {
                            Text("文件夹")
                            Spacer()
                            Text(availableFolders.first(where: { $0.id == folderID })?.name ?? "未分组")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle(existing == nil ? "添加规则" : "编辑规则")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    let item = BlockRuleItem(
                        id: existing?.id ?? UUID(),
                        pattern: pattern,
                        isRegex: isRegex,
                        kind: kind,
                        folderID: folderID,
                        isEnabled: isEnabled
                    )
                    services.settings.upsertRule(item)
                    dismiss()
                }
                .disabled(pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

private struct NewRuleFolderPage: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services

    let kind: BlockRuleKind
    @State private var name = ""

    var body: some View {
        Form {
            Section("文件夹名称") {
                TextField("例如：剧透屏蔽、广告词", text: $name)
            }
        }
        .navigationTitle("新建文件夹")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    services.settings.addFolder(name: name, kind: kind)
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
