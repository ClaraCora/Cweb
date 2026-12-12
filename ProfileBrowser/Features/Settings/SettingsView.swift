import SwiftUI

/// The single entry point for SOCKS and app-level preferences.
@MainActor
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppSettings.appearanceModeKey) private var appearanceModeRaw = AppSettings.defaultAppearanceMode
    @AppStorage(AppSettings.borderBeamEnabledKey) private var borderBeamEnabled = AppSettings.defaultBorderBeamEnabled
    @State private var showsBackup = false
    private let identity = BuildIdentity()

    private var appearanceMode: Binding<AppAppearanceMode> {
        Binding(
            get: { AppAppearanceMode(rawValue: appearanceModeRaw) ?? .system },
            set: { appearanceModeRaw = $0.rawValue }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                appIdentity

                VStack(alignment: .leading, spacing: AppUI.Spacing.row) {
                    sectionHeading("外观")
                    HStack(alignment: .top, spacing: AppUI.Spacing.row) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            SettingsAppearanceOption(mode: mode, isSelected: appearanceMode.wrappedValue == mode) {
                                appearanceMode.wrappedValue = mode
                            }
                        }
                    }
                    Toggle(isOn: $borderBeamEnabled) {
                        HStack(spacing: AppUI.Spacing.row) {
                            Image(systemName: "sparkles")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: AppUI.rowIconSize, height: AppUI.rowIconSize)
                                .workspaceIconTile(tint: .accentColor, cornerRadius: 10)
                                .accessibilityHidden(true)
                            Text("动态流光").font(.body.weight(.medium))
                        }
                    }
                    .frame(minHeight: AppUI.minimumTarget)
                    .padding(.vertical, AppUI.Spacing.tight)
                    .padding(.horizontal, AppUI.Spacing.page)
                    .workspacePanel()
                    .accessibilityHint("控制页面外框的循环光效")
                    .accessibilityIdentifier("settings.borderBeam")
                }

                VStack(alignment: .leading, spacing: AppUI.Spacing.row) {
                    sectionHeading("浏览与自动化")
                    VStack(spacing: 0) {
                        NavigationLink {
                            SocksProxySettingsView(settings: model.socksProxyValidationSettings)
                        } label: {
                            AppSettingsRow("测速与保留规则", detail: proxyPolicySummary, icon: "slider.horizontal.3", tint: .blue)
                        }
                        .accessibilityIdentifier("settings.proxyPolicy")

                        rowDivider

                        NavigationLink {
                            GlobalScriptSettingsView()
                        } label: {
                            AppSettingsRow(
                                "签到脚本",
                                detail: model.globalScriptSettings.enabled ? "进入环境时自动运行" : "手动启动分组签到",
                                icon: "terminal",
                                tint: .indigo,
                                status: model.globalScriptSettings.enabled ? "自动" : "手动"
                            )
                        }
                        .accessibilityIdentifier("settings.script")

                        rowDivider

                        NavigationLink {
                            GroupRunHistoryView()
                        } label: {
                            AppSettingsRow("签到记录", detail: "查看分组任务结果", icon: "clock.arrow.circlepath", tint: .orange, status: "\(model.groupRunHistory.count) 条")
                        }
                        .accessibilityIdentifier("settings.history")
                    }
                    .workspacePanel()
                }

                Button {
                    showsBackup = true
                } label: {
                    AppSettingsRow("加密备份", detail: "导出或恢复加密备份", icon: "lock.shield.fill")
                        .workspacePanel()
                }
                .accessibilityLabel("加密备份")
                .accessibilityHint("导出加密备份或导入已有备份")
                .accessibilityIdentifier("settings.backup")
            }
            .buttonStyle(WorkspaceRowButtonStyle())
            .frame(maxWidth: AppUI.readableWidth)
            .padding(.horizontal, AppUI.workspaceInset)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .background { WorkspaceBackdrop() }
        .accessibilityIdentifier("settings.scroll")
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsBackup) {
            BackupView()
        }
    }

    private var appIdentity: some View {
        NavigationLink {
            AboutSettingsView()
        } label: {
            HStack(spacing: 12) {
                Image("SettingsAppIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("环境浏览器")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Cweb · 版本 \(identity.version)")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(AppUI.secondaryText)
                }
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Text("关于")
                        .font(.subheadline)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(AppUI.secondaryText)
                .accessibilityHidden(true)
            }
            .padding(AppUI.Spacing.page)
            .workspaceOverview()
            .contentShape(Rectangle())
        }
        .accessibilityLabel("关于环境浏览器，版本 \(identity.version)")
        .accessibilityIdentifier("settings.about")
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 2)
    }

    private var rowDivider: some View {
        Divider().padding(.leading, 64).padding(.trailing, 16).accessibilityHidden(true)
    }

    private var proxyPolicySummary: String {
        let settings = model.socksProxyValidationSettings
        let count = settings.maxRetainedCount == 0
            ? "数量不限"
            : "保留 \(settings.maxRetainedCount) 个"
        let order = settings.sortMode == .latencyAscending ? "延迟优先" : "导入顺序"
        return "\(order) · \(count)"
    }

}

private struct SettingsAppearanceOption: View {
    @Environment(\.workspaceMotion) private var motion
    let mode: AppAppearanceMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: AppUI.Spacing.related) {
                ZStack {
                    SettingsAppearancePreview(dark: mode == .dark)
                    if mode == .system {
                        SettingsAppearancePreview(dark: true)
                            .mask {
                                GeometryReader { geometry in
                                    Rectangle()
                                        .frame(width: geometry.size.width / 2)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                            }
                    }
                }
                .frame(height: 68)
                .clipShape(.rect(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(isSelected ? Color.accentColor : Color(.separator), lineWidth: isSelected ? 2 : 0.5)
                        .animation(motion, value: isSelected)
                }

                HStack(spacing: AppUI.Spacing.tight) {
                    Image(systemName: "circle")
                        .foregroundStyle(AppUI.secondaryText)
                        .overlay {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.accentColor)
                                .opacity(isSelected ? 1 : 0)
                                .scaleEffect(isSelected ? 1 : 0.75)
                        }
                        .animation(motion, value: isSelected)
                        .accessibilityHidden(true)
                    Text(mode.title)
                        .foregroundStyle(isSelected ? Color.accentColor : .primary)
                }
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(mode.title)
        .accessibilityValue(isSelected ? "已选择" : "未选择")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance." + mode.rawValue)
    }
}

/// Keep the same layout on both sides of the system appearance preview.
private struct SettingsAppearancePreview: View {
    let dark: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.gradient)
                RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.17))
            }
            .frame(height: 11)
            VStack(spacing: 5) {
                ForEach(0..<2) { index in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.accentColor.opacity(0.24))
                            .frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Capsule().fill(.primary.opacity(0.5)).frame(width: index == 0 ? 28 : 19, height: 3)
                            Capsule().fill(.secondary.opacity(0.4)).frame(width: 14, height: 2)
                        }
                        Spacer(minLength: 0)
                        Capsule().fill(.secondary.opacity(0.5)).frame(width: 6, height: 3)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 6))
        }
        .padding(.horizontal, AppUI.Spacing.related)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { WorkspaceBackdrop() }
        .environment(\.colorScheme, dark ? .dark : .light)
        .accessibilityHidden(true)
    }
}

private struct AboutSettingsView: View {
    @Environment(AppModel.self) private var model
    private let identity = BuildIdentity()
    @State private var copied = false
    var body: some View {
        Form {
            Section {
                Label("环境浏览器 · Cweb", systemImage: "safari")
                    .font(.headline)
                LabeledContent("版本", value: identity.version)
                LabeledContent("构建", value: identity.build)
                LabeledContent("提交", value: identity.commit)
                Button(copied ? "已复制构建信息" : "复制构建信息", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = identity.description
                    copied = true
                }
                if model.websiteCleanupFailureCount > 0 {
                    Text("\(model.websiteCleanupFailureCount) 个旧网站存储清理失败，下次冷启动将重试。")
                        .font(.footnote).foregroundStyle(AppUI.secondaryText)
                }
            }
        }
        .workspaceListBackground()
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }
}
