import SwiftUI

@MainActor
struct ProxyCleanupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var ids: Set<UUID> = []
    @State private var showsConfirmation = false
    @State private var error: PresentedError?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    AppStatusMessage(message: model.proxyDeletionImpact(for: ids), tone: ids.isEmpty ? .neutral : .warning)
                    Text("测速仅更新结果。以下列表根据已保存的保留规则生成，锁定代理不会删除。")
                        .font(.footnote).foregroundStyle(AppUI.secondaryText)
                }
                Section("待清理 \(ids.count) 个") {
                    if ids.isEmpty {
                        Text("当前规则下没有需要清理的代理。")
                            .foregroundStyle(AppUI.secondaryText)
                    }
                    ForEach(model.socksProxies.filter { ids.contains($0.id) }) { proxy in
                        VStack(alignment: .leading, spacing: AppUI.Spacing.tight) {
                            Text(proxy.displayCode ?? proxy.displayAddress)
                                .font(.body.weight(.medium))
                            if proxy.displayCode != nil {
                                Text(proxy.displayAddress)
                                    .font(.footnote).foregroundStyle(AppUI.secondaryText)
                            }
                        }
                    }
                }
            }
            .workspaceListBackground()
            .onAppear { ids = model.proxyCleanupIDs }
            .navigationTitle("清理预览").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("清理", role: .destructive) { showsConfirmation = true }.disabled(ids.isEmpty)
                }
            }
            .alert(item: $error) { Alert(title: Text("清理失败"), message: Text($0.message), dismissButton: .default(Text("好"))) }
            .confirmationDialog("确认清理预览中的代理？", isPresented: $showsConfirmation, titleVisibility: .visible) {
                Button("删除 \(ids.count) 个代理", role: .destructive) {
                    do { try model.deleteSocksProxies(withIDs: ids); dismiss() }
                    catch { self.error = PresentedError(message: error.localizedDescription) }
                }
            }
        }
    }
}
