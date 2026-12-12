import SwiftUI

@MainActor
struct ProfileListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.workspaceMotion) private var motion

    let groupID: UUID
    let onDeleteGroup: ((UUID) -> Void)?

    @State private var searchText = ""
    @State private var todayFilter = 0
    @State private var editorMode: ProfileEditorMode?
    @State private var groupEditor: ProfileGroup?
    @State private var pendingGroupDeletion: ProfileGroup?
    @State private var pendingDeletion: BrowserProfile?
    @State private var pendingClear: BrowserProfile?
    @State private var pendingEntry: BrowserProfile?
    @State private var ipDetectionProfile: BrowserProfile?
    @State private var activeProfile: BrowserProfile?
    @State private var showsGroupCheckIn = false
    @State private var pendingAccountReset: BrowserProfile?
    @State private var checkInController: GroupCheckInController?
    @State private var editMode: EditMode = .inactive
    @State private var profileRowsHeight: CGFloat?
    @State private var isTestingProxies = false
    @State private var testingProxyIDs: Set<UUID> = []
    @State private var proxyTestCompleted = 0
    @State private var proxyTestTotal = 0
    @State private var proxyTestSummary: String?

    init(groupID: UUID, onDeleteGroup: ((UUID) -> Void)? = nil) {
        self.groupID = groupID
        self.onDeleteGroup = onDeleteGroup
    }

    var body: some View {
        confirmationContent
            .safeAreaInset(edge: .top, spacing: 0) {
                if !groupProfiles.isEmpty { checkInControls }
            }
            .environment(\.editMode, $editMode)
    }

    private var navigationContent: some View {
        content
            .workspaceListBackground()
            .navigationTitle(currentGroup?.name ?? "分组")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索环境名称、主页或代理")
            .onAppear(perform: restoreActiveGroupRun)
            .task(id: isTestingProxies) {
                if isTestingProxies { await measureGroupProxies() }
            }
            .navigationDestination(item: $activeProfile) { profile in
                BrowserView(profile: profile, socksProxy: model.socksProxy(for: profile))
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(editMode == .active ? "完成" : "排序") {
                        editMode = editMode == .active ? .inactive : .active
                    }
                    .disabled(!searchText.isEmpty || todayFilter != 0 || isGroupLocked)
                    .accessibilityIdentifier("profiles.reorder")
                    Button("新建", systemImage: "plus") {
                        editorMode = .create
                    }
                    Menu {
                        Picker("今日签到", selection: $todayFilter) {
                            Text("全部环境").tag(0); Text("今天待签到").tag(1); Text("今天已完成").tag(2); Text("需要处理").tag(3)
                        }
                        Button("更新本组余额", systemImage: "arrow.clockwise") {
                            guard let group = currentGroup else { return }
                            checkInController = GroupCheckInController(groupName: group.name, profiles: group.profiles,
                                model: model, groupID: group.id, mode: .balanceOnly)
                            checkInController?.start()
                            showsGroupCheckIn = true
                        }.disabled(isGroupLocked)
                        if let currentGroup {
                            Button("编辑分组", systemImage: "pencil") { groupEditor = currentGroup }
                                .disabled(isGroupLocked)
                        }
                        Button("删除整个分组", systemImage: "trash", role: .destructive) {
                            if let currentGroup {
                                pendingGroupDeletion = currentGroup
                            }
                        }
                        .disabled(currentGroup == nil || isGroupLocked)
                    } label: {
                        Label("更多", systemImage: "ellipsis.circle")
                    }
                }
            }
    }

    private var presentedContent: some View {
        navigationContent
            .sheet(item: $editorMode) { mode in
                ProfileEditorView(
                    profile: mode.profile,
                    defaultGroupName: mode.profile == nil && currentGroup?.name != "未分组"
                        ? currentGroup?.name
                        : nil
                ) { submission in
                    switch submission {
                    case .create(let name, let groupName, let homePage, let userAgent, let color, let socksProxyNumber, let fixedProxyID, let autofillUsername, let autofillPassword):
                        try model.addProfile(
                            name: name,
                            groupName: groupName,
                            homePage: homePage,
                            userAgent: userAgent,
                            color: color,
                            socksProxyNumber: socksProxyNumber,
                            fixedProxyID: fixedProxyID,
                            autofillUsername: autofillUsername,
                            autofillPassword: autofillPassword
                        )
                    case .update(let profile, let autofillUsername, let autofillPassword):
                        try model.updateProfile(
                            profile,
                            autofillUsername: autofillUsername,
                            autofillPassword: autofillPassword
                        )
                    }
                }
            }
            .sheet(item: $groupEditor) { group in
                ProfileGroupEditorView(group: group) { name, code, emoji in
                    try model.updateGroup(
                        id: group.id,
                        name: name,
                        code: code,
                        emoji: emoji
                    )
                }
            }
            .sheet(item: $ipDetectionProfile) { profile in
                IPDetectionView(
                    profile: profile,
                    socksProxy: model.socksProxy(for: profile)
                )
            }
            .fullScreenCover(isPresented: $showsGroupCheckIn) {
                if let checkInController { GroupCheckInView(controller: checkInController) }
            }
    }

    private var deletionContent: some View {
        presentedContent
            .alert("删除整个分组？", isPresented: groupDeletionAlertBinding, presenting: pendingGroupDeletion) { group in
                Button("删除", role: .destructive) {
                    pendingGroupDeletion = nil
                    requestGroupDeletion(group.id)
                }
                Button("取消", role: .cancel) {}
            } message: { group in
                Text("将永久删除“\(group.name)”中的 \(group.profiles.count) 个环境和已保存凭据。旧环境的网站数据将被弃用，且不会被新环境复用。")
            }
            .alert("删除环境？", isPresented: deletionAlertBinding, presenting: pendingDeletion) { profile in
                Button("删除", role: .destructive) {
                    pendingDeletion = nil
                    if groupProfiles.count == 1,
                       model.profiles.contains(where: { $0.id == profile.id }) {
                        requestGroupDeletion(groupID)
                    } else {
                        Task { await model.deleteProfile(profile) }
                    }
                }
                Button("取消", role: .cancel) {}
            } message: { profile in
                Text("将永久删除“\(profile.name)”和已保存凭据。旧环境的网站数据将被弃用，且不会被新环境复用。")
            }
            .alert("清理网站数据？", isPresented: clearAlertBinding, presenting: pendingClear) { profile in
                Button("清理", role: .destructive) {
                    Task { await model.clearWebsiteData(for: profile) }
                }
                Button("取消", role: .cancel) {}
            } message: { profile in
                Text("将清除“\(profile.name)”的 Cookie、缓存和网站存储，但保留该环境和已保存凭据。")
            }
    }

    private var confirmationContent: some View {
        @Bindable var model = model

        return deletionContent
            .alert("进入环境？", isPresented: entryAlertBinding, presenting: pendingEntry) { profile in
                Button("进入") {
                    pendingEntry = nil
                    model.confirmEntry(for: profile)
                    activeProfile = profile
                }
                Button("取消", role: .cancel) {}
            } message: { profile in
                Text(entryConfirmationMessage(for: profile))
            }
            .alert("重置账号识别状态？", isPresented: Binding(get: { pendingAccountReset != nil }, set: { if !$0 { pendingAccountReset = nil } })) {
                Button("重置") {
                    if let profile = pendingAccountReset {
                        do { try model.resetAccountState(for: profile) } catch { model.present(error) }
                    }
                    pendingAccountReset = nil
                }
                Button("取消", role: .cancel) { pendingAccountReset = nil }
            } message: { Text("清除缓存金额和今日签到标记；保留登录数据及凭据。切换网站账号后可使用此操作。") }
            .alert(item: $model.presentedError) { error in
                Alert(
                    title: Text("操作失败"),
                    message: Text(error.message),
                    dismissButton: .default(Text("好"))
                )
            }
    }

    private func restoreActiveGroupRun() {
        guard let run = model.activeGroupRun, run.groupID == groupID else { return }
        checkInController = run
    }

    private var checkInControls: some View {
        let isTaskRunning = checkInController.map { $0.canStop && GroupTaskStatus.current($0).running } ?? false
        return VStack(alignment: .leading, spacing: 0) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    checkInSummary
                    checkInButtons
                }
            } else {
                HStack(spacing: 8) {
                    checkInSummary
                    checkInButtons
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            if isCheckInScriptEmpty {
                Text("签到脚本为空，请先在设置中恢复模板或填写脚本。")
                    .font(.caption)
                    .foregroundStyle(AppUI.secondaryText)
                    .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, AppUI.Spacing.row)
        .padding(.vertical, AppUI.Spacing.tight)
        .frame(maxWidth: AppUI.readableWidth - 2 * AppUI.workspaceInset)
        .beamPanel(cornerRadius: 14, active: isTaskRunning && !showsGroupCheckIn)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, AppUI.workspaceInset)
        .padding(.vertical, 4)
    }

    private var checkInButtons: some View {
        GroupCheckInControls(
            canStart: canStartCheckIn,
            canPause: checkInController?.canPause == true,
            canStop: checkInController?.canStop == true,
            start: startCheckIn,
            pause: { checkInController?.pause() },
            stop: { checkInController?.stop() }
        )
    }

    @ViewBuilder
    private var checkInSummary: some View {
        if let checkInController, checkInController.canStop {
            let status = GroupTaskStatus.current(checkInController)
            let taskPage = checkInController.mode == .balanceOnly ? "返回余额页面" : "返回签到页面"
            Button {
                showsGroupCheckIn = true
            } label: {
                HStack(spacing: 6) {
                    status.icon
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(checkInController.queue.index + 1)/\(checkInController.queue.profileIDs.count) · \(status.title)")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                        Text(taskPage)
                            .font(.caption)
                            .foregroundStyle(AppUI.secondaryText)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(taskPage)，第 \(checkInController.queue.index + 1) 个，共 \(checkInController.queue.profileIDs.count) 个，\(status.title)")
        } else {
            let balanceOnly = taskMode == .balanceOnly
            HStack(spacing: AppUI.Spacing.related) {
                GroupTaskIcon(symbol: balanceOnly ? "arrow.triangle.2.circlepath" : "calendar", tint: .accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.pendingGroupRun?.groupID == groupID ? "恢复上次任务" : "分组签到")
                        .font(.subheadline.weight(.semibold))
                    Text(balanceOnly ? "按序更新余额" : "按序执行，跳过已签到")
                        .font(.caption)
                        .foregroundStyle(AppUI.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityHint(taskMode == .balanceOnly ? "继续按序更新本组余额" : "今天已完成签到的环境会自动跳过")
        }
    }

    private var canStartCheckIn: Bool {
        editMode != .active && !groupProfiles.isEmpty && !isTestingProxies
            && !isCheckInScriptEmpty
            && (checkInController?.canStop != true || checkInController?.canStart == true)
    }

    private var isCheckInScriptEmpty: Bool {
        taskMode == .checkIn && model.globalScriptSettings.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var taskMode: GroupRunMode {
        if let checkInController, checkInController.canStop { return checkInController.mode }
        if let record = model.pendingGroupRun, record.groupID == groupID { return record.mode ?? .checkIn }
        return .checkIn
    }

    private func startCheckIn() {
        if checkInController?.canStop != true {
            guard let group = currentGroup else { return }
            checkInController = model.groupRun(for: group)
        }
        checkInController?.start()
        showsGroupCheckIn = checkInController != nil
    }

    @ViewBuilder
    private var content: some View {
        let members = groupProfiles
        let visibleProfiles = filteredProfiles(members)
        if visibleProfiles.isEmpty && !members.isEmpty {
            ContentUnavailableView {
                Label("没有符合条件的环境", systemImage: "line.3.horizontal.decrease")
            } description: {
                Text("调整搜索内容或今日签到筛选后重试。")
            } actions: {
                Button("显示全部环境") {
                    searchText = ""
                    todayFilter = 0
                }
                .buttonStyle(.bordered)
            }
        } else if visibleProfiles.isEmpty {
            ContentUnavailableView {
                Label("这个分组还没有环境", systemImage: "person.crop.square")
            } actions: {
                Button("新建环境", systemImage: "plus") {
                    editorMode = .create
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            VStack(alignment: .leading, spacing: AppUI.Spacing.related) {
                groupProxyHeader(for: visibleProfiles)
                    .padding(.horizontal, AppUI.Spacing.page)
                profileRows(visibleProfiles)
                if let proxyTestSummary {
                    Text(proxyTestSummary)
                        .font(.footnote)
                        .foregroundStyle(AppUI.secondaryText)
                        .padding(.horizontal, AppUI.Spacing.page)
                }
            }
            .frame(maxWidth: AppUI.readableWidth)
            .padding(.horizontal, AppUI.workspaceInset)
            .padding(.bottom, AppUI.Spacing.related)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func profileRows(_ profiles: [BrowserProfile]) -> some View {
        let cornerRadius = AppUI.panelRadius
        return List {
            ForEach(profiles) { profile in
                profileButton(for: profile)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: AppUI.Spacing.page, bottom: 6, trailing: AppUI.Spacing.page))
                    .listRowSeparator(.hidden, edges: .top)
                    .listRowSeparator(profile.id == profiles.last?.id ? .hidden : .visible, edges: .bottom)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in AppUI.rowIconSize + AppUI.Spacing.row }
            }
            .onMove { offsets, destination in
                do {
                    try model.moveProfiles(profiles.map(\.id), fromOffsets: offsets, toOffset: destination)
                } catch {
                    model.present(error)
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            ceil(geometry.contentSize.height)
        } action: { _, height in
            // Keep short lists snug and let long lists scroll inside the same panel.
            profileRowsHeight = height > 0 ? height : nil
        }
        .frame(maxHeight: profileRowsHeight)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .circular))
        .workspacePanel(cornerRadius: cornerRadius, flowingBorder: editMode != .active && !showsGroupCheckIn)
    }

    private func groupProxyHeader(for profiles: [BrowserProfile]) -> some View {
        let count = profileCount(profiles.count)
        let test = proxyTestButton(hasProxy: profiles.contains { model.socksProxy(for: $0) != nil })
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: AppUI.Spacing.related) {
                count.fixedSize()
                Spacer(minLength: AppUI.Spacing.related)
                test.fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                count
                test
            }
        }
        .textCase(nil)
    }

    private func profileCount(_ count: Int) -> some View {
        Text(todayFilter == 0 ? "\(count) 个环境" : "\(todayFilter == 1 ? "待签到" : todayFilter == 2 ? "已完成" : "需处理") · \(count) 个环境")
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(.primary)
    }

    private func proxyTestButton(hasProxy: Bool) -> some View {
        Button {
            isTestingProxies = true
        } label: {
            Group {
                if isTestingProxies {
                    HStack(spacing: AppUI.Spacing.tight) {
                        ProgressView().controlSize(.small)
                        Text("测速 \(proxyTestCompleted)/\(proxyTestTotal)")
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(motion, value: proxyTestCompleted)
                    }
                } else {
                    Label("批量测速", systemImage: "bolt.horizontal")
                }
            }
            .font(.footnote.weight(.medium))
            .frame(minWidth: AppUI.minimumTarget, minHeight: AppUI.minimumTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(isTestingProxies || editMode == .active || checkInController?.canStop == true
            || !hasProxy)
        .accessibilityHint("仅测本组使用的代理，共用代理只测一次，直连环境不参与")
        .accessibilityIdentifier("profiles.testProxies")
    }

    private func measureGroupProxies() async {
        let profiles = filteredProfiles(groupProfiles)
        let targets = model.groupProxyTargets(for: profiles)
        testingProxyIDs = Set(targets.map(\.id))
        proxyTestCompleted = 0
        proxyTestTotal = targets.count
        proxyTestSummary = nil
        defer {
            isTestingProxies = false
            testingProxyIDs = []
        }
        do {
            let results = try await model.validateGroupProxyLatencies(for: profiles) { completed, total in
                proxyTestCompleted = completed
                proxyTestTotal = total
            }
            let available = results.filter { $0.status == .available }.count
            proxyTestSummary = results.isEmpty
                ? "代理或测速规则已变化，请重新测速。"
                : "已测 \(results.count) 个代理 · 可用 \(available) · 不可用 \(results.count - available)"
        } catch is CancellationError {
            proxyTestSummary = nil
        } catch {
            proxyTestSummary = "测速结果未保存，请重试。"
            model.present(error)
        }
    }

    private var isGroupLocked: Bool { !model.reservedProfileIDs.isDisjoint(with: Set(groupProfiles.map(\.id))) }

    private func filteredProfiles(_ members: [BrowserProfile]) -> [BrowserProfile] {
        guard !searchText.isEmpty || todayFilter != 0 else { return members }
        return members.filter { profile in
            if !searchText.isEmpty {
                let label = profile.name + " " + profile.homePageHost + " " + proxySummary(for: profile)
                guard label.localizedStandardContains(searchText) else { return false }
            }
            switch todayFilter {
            case 0: return true
            case 1: return model.shouldRunAutomation(for: profile)
            case 2: return !model.shouldRunAutomation(for: profile)
            case 3: return profile.balanceReadError != nil || (profile.cachedBalance != nil && profile.balanceSourceVerified != true)
                || model.entryPreflightIssue(for: profile) != nil
            default: return false
            }
        }
    }

    private var groupProfiles: [BrowserProfile] {
        let groupName = currentGroup?.name
        return model.sortedProfiles.filter { profile in
            if let profileGroupID = profile.groupID {
                return profileGroupID == groupID
            }
            return profile.displayGroupName == groupName
        }
    }

    private var currentGroup: ProfileGroup? {
        model.profileGroups.first { $0.id == groupID }
    }

    private func entryConfirmationMessage(for profile: BrowserProfile) -> String {
        let environment = "将使用“\(profile.name)”的独立网站数据和 User-Agent 打开主页。"
        if profile.unresolvedProxyNumber != nil {
            return "此环境需要重新选择代理。请先编辑环境，明确选择代理或不使用代理；处理前不会联网。"
        }
        guard let proxyNumber = model.proxyNumber(for: profile) else {
            return "\(environment)\n\n代理：未选择，将使用设备当前网络。"
        }
        guard let proxy = model.socksProxy(for: profile) else {
            return "\(environment)\n\n代理：已选择第 \(proxyNumber) 号，但该编号当前不存在；进入后不会改用直连。"
        }

        let name = proxy.displayCode.map { "\($0) · " } ?? ""
        return "\(environment)\n\n代理：第 \(proxyNumber) 号 · \(name)\(proxy.displayAddress)。"
    }

    private func profileButton(for profile: BrowserProfile) -> some View {
        Button {
            guard editMode != .active else { return }
            guard !model.reservedProfileIDs.contains(profile.id) else {
                model.present(ProfileError.taskInProgress); return
            }
            if model.entryPreflightIssue(for: profile) != nil {
                editorMode = .edit(profile)
            } else if model.needsEntryConfirmation(for: profile) { pendingEntry = profile }
            else { activeProfile = profile }
        } label: {
            ProfileRow(
                profile: profile,
                balance: model.balance(for: profile),
                balanceStatus: model.balanceStatus(for: profile),
                todayCompleted: !model.shouldRunAutomation(for: profile),
                proxyMeasuredAt: model.socksProxy(for: profile)?.latestMeasurement?.checkedAt,
                proxySummary: proxySummary(for: profile),
                proxyLatency: proxyLatency(for: profile),
                isBusy: model.busyProfileID == profile.id
            )
        }
        .buttonStyle(WorkspaceRowButtonStyle())
        .accessibilityIdentifier("profile.\(profile.id.uuidString)")
        .disabled(model.busyProfileID == profile.id)
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if !model.reservedProfileIDs.contains(profile.id) {
            Button("清理", systemImage: "eraser") {
                pendingClear = profile
            }
            .tint(.orange)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !model.reservedProfileIDs.contains(profile.id) {
            Button("删除", systemImage: "trash", role: .destructive) {
                pendingDeletion = profile
            }
            Button("编辑", systemImage: "pencil") {
                editorMode = .edit(profile)
            }
            .tint(.indigo)
            }
        }
        .contextMenu {
            if let checkedAt = model.socksProxy(for: profile)?.latestMeasurement?.checkedAt {
                Text("代理测于 \(checkedAt.formatted(date: .abbreviated, time: .shortened))")
            }
            if !model.reservedProfileIDs.contains(profile.id) {
            Button("编辑环境", systemImage: "pencil") {
                editorMode = .edit(profile)
            }
            Button("复制环境", systemImage: "plus.square.on.square") {
                do {
                    try model.duplicateProfile(profile)
                } catch {
                    model.present(error)
                }
            }
            Button("IP 检测", systemImage: "network") {
                ipDetectionProfile = profile
            }
            Button("重新读取余额", systemImage: "arrow.clockwise") {
                checkInController = GroupCheckInController(groupName: profile.displayGroupName, profiles: [profile], model: model, mode: .balanceOnly)
                checkInController?.start()
                showsGroupCheckIn = true
            }
            Button("重置账号识别状态", systemImage: "person.crop.circle.badge.arrow.trianglehead.counterclockwise") { pendingAccountReset = profile }
            Button("清除缓存金额", systemImage: "dollarsign.arrow.trianglehead.counterclockwise") {
                do {
                    try model.resetCachedBalance(for: profile)
                } catch {
                    model.present(error)
                }
            }
            Button("清理网站数据", systemImage: "eraser") {
                pendingClear = profile
            }
            Divider()
            Button("删除环境", systemImage: "trash", role: .destructive) {
                pendingDeletion = profile
            }
            }
        }
    }

    private var deletionAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        )
    }

    private func proxySummary(for profile: BrowserProfile) -> String {
        if profile.unresolvedProxyNumber != nil { return "代理待选择 · 已阻止联网" }
        if profile.fixedProxyID != nil, model.socksProxy(for: profile) == nil { return "固定代理缺失 · 已阻止联网" }
        guard let number = model.proxyNumber(for: profile) else { return "设备网络" }
        guard let proxy = model.socksProxy(for: profile) else { return "第 \(number) 号代理（缺失）" }
        return "\(profile.fixedProxyID != nil ? "固定代理" : "第 \(number) 号代理")\(proxy.displayCode.map { " · \($0)" } ?? "")"
    }

    private func proxyLatency(for profile: BrowserProfile) -> ProfileProxyLatency {
        if profile.unresolvedProxyNumber != nil { return .missing }
        guard profile.socksProxyNumber != nil || profile.fixedProxyID != nil else { return .direct }
        guard let proxy = model.socksProxy(for: profile) else { return .missing }
        let status = proxy.latestStatus
        let latency = proxy.latestLatency
        if testingProxyIDs.contains(proxy.id) {
            return .testing(status == .available ? latency : nil)
        }
        switch status {
        case .untested: return .untested
        case .unavailable: return .unavailable
        case .available:
            return latency.map { .available($0) } ?? .untested
        }
    }

    private var groupDeletionAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingGroupDeletion != nil },
            set: { if !$0 { pendingGroupDeletion = nil } }
        )
    }

    private var clearAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingClear != nil },
            set: { if !$0 { pendingClear = nil } }
        )
    }

    private var entryAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingEntry != nil },
            set: { if !$0 { pendingEntry = nil } }
        )
    }

    private func requestGroupDeletion(_ id: UUID) {
        if let onDeleteGroup {
            onDeleteGroup(id)
            return
        }

        dismiss()
        Task { @MainActor in
            await Task.yield()
            await model.deleteProfiles(inGroupID: id)
        }
    }
}

@MainActor
private struct ProfileRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let profile: BrowserProfile
    let balance: String?
    let balanceStatus: String?
    let todayCompleted: Bool
    let proxyMeasuredAt: Date?
    let proxySummary: String
    let proxyLatency: ProfileProxyLatency
    let isBusy: Bool

    var body: some View {
        HStack(alignment: .center, spacing: AppUI.Spacing.row) {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "person.crop.square.fill")
                    .foregroundStyle(profile.color.color)
                    .font(.title3)
                    .frame(width: AppUI.rowIconSize, height: AppUI.rowIconSize)
                    .workspaceIconTile(tint: profile.color.color)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: AppUI.Spacing.tight) {
                nameAndLatency
                Text("\(profile.homePageHost) · \(proxySummary)")
                    .font(.caption)
                    .foregroundStyle(AppUI.secondaryText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .truncationMode(.middle)
                contextLine
                if dynamicTypeSize.isAccessibilitySize { balanceLabel }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !dynamicTypeSize.isAccessibilitySize { balanceLabel }

            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("正在处理")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 44)
        .padding(.vertical, AppUI.Spacing.tight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(profile.name)，\(proxyLatency.accessibilityDescription)\(balance.map { "，余额 \($0)" } ?? "")，\(todayCompleted ? "今日已完成，" : "")\(balanceStatus ?? "")，主页 \(profile.homePageHost)，\(proxySummary)\(proxyMeasuredAt.map { "，代理测于 " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")")
        .accessibilityHint("轻点进入环境，长按查看更多操作和测速时间")
    }

    @ViewBuilder
    private var contextLine: some View {
        if todayCompleted || balanceStatus != nil {
            // A single wrapping Text has an intrinsic height. Adaptive Label
            // styles inside a list Button can hide the title, while fitting
            // alternative stacks can consume the row's proposed height.
            Text("\(completionText)\(balanceContextText)")
                .font(.caption)
                .foregroundStyle(AppUI.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("profile.context.\(profile.id.uuidString)")
        }
    }

    private var completionText: Text {
        if todayCompleted {
            Text("\(Image(systemName: "checkmark.circle")) 今日已完成")
                .foregroundStyle(AppUI.success)
        } else {
            Text("")
        }
    }

    private var balanceContextText: String {
        guard let balanceStatus else { return "" }
        return (todayCompleted ? " · " : "") + balanceStatus
    }

    private var nameAndLatency: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            nameLabel
            latencyLabel
        }
    }

    private var latencyLabel: some View {
        // Use Text so automatic Label styles cannot hide the milliseconds.
        // Reserve the result's full width; only the environment name truncates.
        Text(proxyLatency.title)
            .font(.caption.weight(.medium).monospacedDigit())
            .foregroundStyle(proxyLatency.foregroundColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(proxyLatency.foregroundColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
    }

    private var nameLabel: some View {
        Text(profile.name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    @ViewBuilder
    private var balanceLabel: some View {
        if let balance {
            Text(balance)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("余额 \(balance)")
        }
    }
}

private enum ProfileProxyLatency {
    case direct, missing, untested, unavailable
    case testing(Int?)
    case available(Int)

    var title: String {
        switch self {
        case .direct: "直连"
        case .missing: "代理缺失"
        case .untested: "未测速"
        case .testing(let milliseconds): milliseconds.map { "\($0) ms" } ?? "测速中"
        case .unavailable: "不可用"
        case .available(let milliseconds): "\(milliseconds) ms"
        }
    }

    var accessibilityDescription: String {
        switch self {
        case .available(let milliseconds): return "代理延迟 \(milliseconds) 毫秒"
        case .testing(let milliseconds):
            return milliseconds.map { "代理延迟 \($0) 毫秒，正在重新测速" } ?? "正在测速"
        case .direct, .missing, .untested, .unavailable: return title
        }
    }

    var foregroundColor: Color {
        switch self {
        case .available(let milliseconds), .testing(.some(let milliseconds)):
            AppUI.latencyColor(milliseconds)
        case .missing, .unavailable:
            AppUI.danger
        case .direct, .untested, .testing(.none):
            AppUI.secondaryText
        }
    }
}
