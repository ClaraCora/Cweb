import SwiftUI

/// Settings for the user-initiated SOCKS validation pass. The view keeps a
/// local draft so cancelling a sheet/navigation transition never changes the
/// active policy halfway through editing.
@MainActor
struct SocksProxySettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var draft: SocksProxyValidationSettings
    @State private var presentedError: PresentedError?
    @State private var showsResetConfirmation = false
    @State private var retainedCountText: String
    @State private var timeoutText: String
    @State private var concurrentText: String

    init(settings: SocksProxyValidationSettings = .defaults) {
        _draft = State(initialValue: settings.normalized)
        _retainedCountText = State(initialValue: String(settings.normalized.maxRetainedCount))
        _timeoutText = State(initialValue: String(settings.normalized.timeoutSeconds))
        _concurrentText = State(initialValue: String(settings.normalized.maxConcurrent))
    }

    var body: some View {
        Form {
            Section {
                Toggle("清理时只保留可用代理", isOn: $draft.retainOnlyAvailable)

                IntegerSettingField(title: "最多保留", text: $retainedCountText, range: 0...500, unit: "个")

                Picker("编号顺序", selection: $draft.sortMode) {
                    ForEach(SocksProxySortMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            } header: {
                Text("手动清理规则")
            } footer: {
                VStack(alignment: .leading, spacing: AppUI.Spacing.related) {
                    Text("0 表示不限数量；锁定代理始终保留。")
                    Text(draft.sortMode.explanation)
                    AppStatusMessage(
                        message: "环境保存的是显示编号。切换编号顺序后，已有环境可能会指向另一条代理。",
                        tone: .warning
                    )
                }
                .foregroundStyle(AppUI.secondaryText)
            }
            .textCase(nil)

            Section {
                IntegerSettingField(title: "单个代理超时", text: $timeoutText, range: 1...60, unit: "秒")
                IntegerSettingField(title: "最大并发数", text: $concurrentText, range: 1...32, unit: "个")
            } header: {
                Text("测试性能")
            } footer: {
                Text("并发数越高，批量测试完成得越快，但可能增加网络和设备负载。")
                    .foregroundStyle(AppUI.secondaryText)
            }
            .textCase(nil)

            Section {
                FormField("HTTPS 测速地址") {
                    TextField("https://www.gstatic.com/generate_204", text: $draft.targetURLString, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .lineLimit(1...3)
                        .accessibilityLabel("HTTPS 测速地址")
                    if !isValidTargetURL {
                        InlineValidationMessage(message: "请输入完整的 HTTPS 地址。")
                    }
                }

                Toggle("TLS 握手测速", isOn: $draft.verifiesTLS)
            } header: {
                Text("测试目标")
            } footer: {
                Text(tlsDescription)
                    .foregroundStyle(AppUI.secondaryText)
            }
            .textCase(nil)

            Section {
                Button("恢复默认设置", systemImage: "arrow.counterclockwise") {
                    showsResetConfirmation = true
                }
                .disabled(editedSettings == SocksProxyValidationSettings.defaults)
            } footer: {
                Text("默认值：清理时只保留可用代理、最多 30 个、按延迟排序，使用 https://example.com/ 并验证 TLS。测速不会删除记录。请从“更多”打开“预览规则清理”，确认影响后再删除。")
            }
        }
        .workspaceListBackground()
        .navigationTitle("测速与保留规则")
        .navigationBarTitleDisplayMode(.inline)
        .editorDismissProtection(isModified: hasChanges)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    save()
                }
                .disabled(!hasChanges || !isValidTargetURL || editedSettings == nil)
            }
        }
        .alert("恢复默认设置？", isPresented: $showsResetConfirmation) {
            Button("恢复", role: .destructive) {
                let defaults = SocksProxyValidationSettings.defaults
                draft = defaults
                retainedCountText = String(defaults.maxRetainedCount)
                timeoutText = String(defaults.timeoutSeconds)
                concurrentText = String(defaults.maxConcurrent)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前页面中的修改会被替换为默认值，点击“保存”后才会生效。")
        }
        .alert(item: $presentedError) { error in
            Alert(
                title: Text("保存失败"),
                message: Text(error.message),
                dismissButton: .default(Text("好"))
            )
        }
    }

    private var hasChanges: Bool {
        editedSettings != model.socksProxyValidationSettings.normalized
    }

    private var isValidTargetURL: Bool {
        SocksProxyValidationSettings.targetURL(from: draft.targetURLString) != nil
    }

    private var editedSettings: SocksProxyValidationSettings? {
        guard let count = Int(retainedCountText), (0...500).contains(count),
              let timeout = Int(timeoutText), (1...60).contains(timeout),
              let concurrent = Int(concurrentText), (1...32).contains(concurrent) else { return nil }
        var value = draft
        value.maxRetainedCount = count
        value.timeoutSeconds = timeout
        value.maxConcurrent = concurrent
        return value.normalized
    }

    private var tlsDescription: String {
        draft.verifiesTLS
            ? "通过代理完成 TLS 握手及证书校验即结束，不请求网页内容。测速只使用上方地址的主机和端口。"
            : "只验证 SOCKS CONNECT，不执行 TLS 握手；可能保留无法打开 HTTPS 页面的节点。"
    }

    private func save() {
        guard let editedSettings, isValidTargetURL else { return }
        do {
            try model.updateSocksProxyValidationSettings(editedSettings)
            dismiss()
        } catch {
            presentedError = PresentedError(message: error.localizedDescription)
        }
    }
}
