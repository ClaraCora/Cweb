import SwiftUI

@MainActor
struct GroupCheckInView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.workspaceMotion) private var motion
    @Environment(AppModel.self) private var model
    @State private var retryController: GroupCheckInController?
    let controller: GroupCheckInController
    @State private var showsTaskDetails = false
    @State private var showsBrowserChrome = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let session = controller.session {
                    taskBar
                    BrowserView(
                        session: session,
                        automationSettings: controller.settings,
                        automationIsPaused: controller.isPaused,
                        automaticallyRefreshesBalance: controller.mode != .balanceOnly,
                        browserChromePresentation: $showsBrowserChrome
                    ) { [weak run = controller] id, event in
                        run?.receive(id, event)
                    }
                        .id(session.profile.id)
                } else if !controller.hasStarted {
                    preflight
                } else {
                    results
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        controller.pause()
                        dismiss()
                    } label: {
                        if controller.session == nil {
                            Text("完成")
                        } else {
                            Label("分组", systemImage: "chevron.left")
                                .labelStyle(.titleAndIcon)
                        }
                    }
                    .accessibilityLabel(controller.session == nil ? "完成" : "返回分组")
                    .accessibilityHint(controller.session == nil ? "关闭任务页面" : "暂停当前任务并返回分组")
                }
            }
        }
        .interactiveDismissDisabled(controller.session != nil)
        .task(id: controller.session?.profile.id) {
            guard let activeSession = controller.session else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard controller.session === activeSession else { return }
                guard scenePhase == .active else { continue }
                await controller.recheck()
            }
        }
        .sheet(item: $retryController) { GroupCheckInView(controller: $0) }
        .onChange(of: controller.session?.automationState) { _, state in
            switch state {
            case .captcha: showsTaskDetails = false
            case .error, .noButton: showsTaskDetails = true
            default: break
            }
        }
        .onChange(of: controller.session?.profile.id) { _, _ in
            showsBrowserChrome = false
            showsTaskDetails = false
        }
        .onDisappear { controller.pause() }
    }

    private var navigationTitle: String {
        if let session = controller.session { return session.profile.name }
        if !controller.hasStarted { return "开始前确认" }
        return controller.groupName + (controller.mode == .balanceOnly ? "余额结果" : "签到结果")
    }

    private var preflight: some View {
        List {
            Section("环境检查") {
                if controller.preflightIssues.isEmpty {
                    AppStatusMessage(message: "以下环境的入口或网络路径发生变化，请确认后开始。", tone: .warning)
                } else {
                    ForEach(controller.preflightIssues, id: \.self) { AppStatusMessage(message: $0, tone: .warning) }
                    Text("可以返回编辑相关环境，或将异常环境标记为待处理后继续。")
                        .font(.footnote)
                        .foregroundStyle(AppUI.secondaryText)
                }
                ForEach(controller.changedEntries) { profile in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.name).font(.headline)
                        Text(profile.homePageHost)
                            .font(.subheadline).foregroundStyle(AppUI.secondaryText)
                        Text(model.socksProxy(for: profile).map { $0.displayCode ?? $0.displayAddress } ?? "设备网络")
                            .font(.footnote).foregroundStyle(AppUI.secondaryText)
                    }
                }
                Button("确认并开始") { controller.confirmAndStart() }
                    .disabled(!controller.preflightIssues.isEmpty)
                if !controller.preflightIssues.isEmpty {
                    Button("异常项待处理，开始其余环境") { controller.excludeUnavailableAndStart() }
                        .accessibilityIdentifier("groupCheckIn.startAvailable")
                }
            }
        }
        .workspaceListBackground()
    }

    private var taskBar: some View {
        let status = GroupTaskStatus.current(controller)
        return VStack(spacing: 0) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    taskSummary(status)
                    taskControls.frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: 8) {
                    taskSummary(status)
                    taskControls
                }
            }
            if let session = controller.session, session.automationState == .captcha {
                Divider()
                captchaPrompt(for: session)
            }
            if showsTaskDetails {
                VStack(spacing: 0) {
                    Divider()
                    taskDetails.padding(.bottom, AppUI.Spacing.tight)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, AppUI.Spacing.row)
        .frame(maxWidth: AppUI.readableWidth - 2 * AppUI.Spacing.page)
        .beamPanel(cornerRadius: 14, active: status.running)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, AppUI.Spacing.page)
        .padding(.vertical, 4)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var taskControls: some View {
        GroupCheckInControls(
            canStart: controller.canStart, canPause: controller.canPause, canStop: controller.canStop,
            start: controller.start, pause: controller.pause, stop: controller.stop
        )
        .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
    }

    private func captchaPrompt(for session: BrowserSession) -> some View {
        HStack(spacing: AppUI.Spacing.related) {
            Text(controller.isPaused ? "点击“继续”恢复任务" : "请先在网页中完成验证")
                .font(.footnote)
                .foregroundStyle(AppUI.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Task {
                    guard controller.session === session, !controller.isPaused,
                          session.automationState == .captcha else { return }
                    await session.resumeAutomation()
                }
            } label: {
                Text("继续检测")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: AppUI.minimumTarget, minHeight: AppUI.minimumTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(controller.isPaused)
            .accessibilityHint("在网页上手动完成验证后，继续当前环境")
            .accessibilityIdentifier("groupCheckIn.resumeCaptcha")
        }
    }

    private func taskSummary(_ status: GroupTaskStatus) -> some View {
        Button {
            withAnimation(motion) { showsTaskDetails.toggle() }
        } label: {
            HStack(spacing: 6) {
                status.icon
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(controller.queue.index + 1)/\(controller.queue.profileIDs.count)")
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(status.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(status.tint)
                }
                .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundStyle(AppUI.secondaryText)
                    .rotationEffect(.degrees(showsTaskDetails ? 180 : 0))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(WorkspaceRowButtonStyle())
        .accessibilityLabel("本组第 \(controller.queue.index + 1) 个，共 \(controller.queue.profileIDs.count) 个，\(status.title)，\(currentHost)")
        .accessibilityValue(controller.session?.automationMessage ?? "")
        .accessibilityHint(showsTaskDetails ? "收起任务详情" : "展开任务详情和浏览器工具入口")
        .accessibilityIdentifier("groupCheckIn.details")
    }

    private var taskDetails: some View {
        VStack(alignment: .leading, spacing: AppUI.Spacing.related) {
            VStack(alignment: .leading, spacing: AppUI.Spacing.tight) {
                Text(controller.groupName)
                    .font(.subheadline.weight(.medium))
                GroupRunCounts(queue: controller.queue)
            }
            ProgressView(value: Double(controller.queue.index), total: Double(max(1, controller.queue.profileIDs.count)))
                .accessibilityLabel("已处理的环境")
            if let message = controller.session?.automationMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if controller.isPaused && controller.session?.automationState != .captcha {
                Text("点击“继续”恢复当前任务。")
                    .font(.caption)
                    .foregroundStyle(AppUI.secondaryText)
            }
            if controller.session?.automationState == .error {
                Button {
                    Task { await controller.session?.resumeAutomation() }
                } label: {
                    Label("重新尝试签到", systemImage: "arrow.clockwise")
                }
                .buttonStyle(WorkspaceActionStyle(prominent: true))
                .disabled(controller.isPaused || controller.isRefreshingBalance)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AppUI.Spacing.page) { detailActions }
                VStack(alignment: .leading, spacing: 0) { detailActions }
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var detailActions: some View {
        Button { controller.skip() } label: {
            detailActionLabel("跳过当前环境", symbol: "forward.end")
        }
        .disabled(!controller.canSkip)
        Button {
            withAnimation(motion) {
                showsBrowserChrome.toggle()
                showsTaskDetails = false
            }
        } label: {
            detailActionLabel(showsBrowserChrome ? "收起浏览器工具" : "浏览器工具", symbol: "safari")
        }
    }

    private func detailActionLabel(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: AppUI.minimumTarget, minHeight: AppUI.minimumTarget)
            .contentShape(Rectangle())
    }

    private var currentHost: String {
        controller.session?.currentOrigin?.host ?? controller.session?.profile.homePageHost ?? ""
    }

    private var results: some View {
        List {
            Section {
                AppStatusMessage(
                    message: controller.queue.isFinished ? "本组已处理完毕" : (controller.mode == .balanceOnly ? "余额更新已停止" : "本组签到已停止"),
                    tone: controller.queue.isFinished ? .success : .neutral,
                    symbol: controller.queue.isFinished ? nil : "stop.circle"
                )
                GroupRunCounts(queue: controller.queue)
            }
            Section {
                Button("重试未完成项") { retry(balanceOnly: false) }
                    .disabled(controller.record.retryProfileIDs.isEmpty)
                Button("仅重试余额") { retry(balanceOnly: true) }
                    .disabled(controller.record.balanceRetryProfileIDs.isEmpty)
            }
            Section("环境结果") {
                ForEach(controller.profiles) { profile in
                    GroupRunResultRow(name: profile.name, outcome: controller.queue.outcomes[profile.id], detail: controller.details[profile.id])
                }
            }
        }
        .workspaceListBackground()
    }

    private func retry(balanceOnly: Bool) {
        let next = model.retryGroupRun(controller.record, balanceOnly: balanceOnly)
        next.start()
        retryController = next
    }
}
