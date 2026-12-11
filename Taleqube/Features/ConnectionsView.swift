import SwiftUI
import UniformTypeIdentifiers

struct ConnectionsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var values:[String:String] = [:]
    @State private var savedValues:[String:String] = [:]
    @State private var leaving = false
    @State private var error = ""
    @State private var showLocalReset = false
    @State private var resetSeconds = 5
    @AppStorage(LocalReset.pendingKey) private var resetPending = false
    @State private var archivePassword = ""
    @State private var importPassword = ""
    @State private var importingArchive = false
    @State private var exportingArchive = false
    @State private var exportFile = false
    @State private var importFile = false
    @State private var readingArchive = false
    @State private var archiveReadError = ""
    @State private var exportDocument = LibraryDocument()
    @State private var diagnosticExport: DiagnosticExport?
    @State private var exportName = "Taleqube-library"
    @State private var bangumiAccount = ""
    @State private var path: [String] = []
    @State private var cacheUsage = 0
    @State private var managingCache = false
    @State private var pendingArchive:Data?
    @State private var importSummary = ""
    @State private var dataNotice = ""
    @AppStorage("artwork.cacheLimitMB") private var cacheLimit = 512
    @State private var authenticating = false
    @AppStorage("anilist.clientID") private var anilistClientID = ""
    @Environment(AppStore.self) private var appStore
    @State private var traktLogin = false
    @AppStorage(CatalogContentPolicy.extendedCatalogKey) private var extendedCatalog = false
    @State private var aboutVersionTaps = 0
    @State private var showExtendedCatalogControl = false
    @Environment(TrackingStore.self) private var tracker
    var body: some View {
        NavigationStack(path: $path) {
            List {
                HStack(spacing:12) {
                    Image("BrandMark").resizable().scaledToFit().frame(width:56,height:56)
                    VStack(alignment:.leading) {
                        Text("Taleqube").font(.system(.title2,design:.rounded).bold())
                        Text("把热爱，收藏成宇宙。").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if authenticating { TQBanner(kind:.info,message:"正在连接",isWorking:true) }
                Section("账号") {
                    ForEach([Catalog.anilist, .trakt, .tmdb, .mal, .bangumi]) { service in
                        NavigationLink(value: service.rawValue) {
                            HStack {
                                TQPlatformMark(platform:service,size:28)
                                Text(service.title)
                                Spacer()
                                let state = AccountHealth.shared.states[service]
                                if state == .expired { Circle().fill(.red).frame(width:8,height:8) }
                                Text(state?.title ?? (values[service.rawValue + ".token"]?.isEmpty == false ? "等待验证" : "未登录"))
                                    .font(.footnote).foregroundStyle(state == .expired ? Color.red : state == .unavailable ? .orange : .secondary)
                                if CloudSync.shared.conflictRows.contains(where:{ $0.id == "settings/credential/" + service.rawValue }) {
                                    Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityLabel("凭据冲突")
                                }
                            }
                        }
                    }
                }
                Section {
                    Button("检查所有账号") { Task { await PlatformLogin.shared.checkAccounts(force:true) } }
                    NavigationLink { CloudSyncView() } label: {
                        VStack(alignment:.leading,spacing:4) {
                            Text("账号凭据云同步")
                            Text(CloudSync.shared.configuration.enabled ? (CloudSync.shared.error.map { "同步失败：" + $0 } ?? (CloudSync.shared.credentialsPending ? "凭据已保存 · 等待同步" : CloudSync.shared.phase)) : "未启用 · 仅保存到本机钥匙串")
                                .font(.caption).foregroundStyle(CloudSync.shared.error == nil ? Color.secondary : .red)
                        }
                    }
                } footer: { Text("启用云同步后，登录、刷新和断开连接会自动同步；连续修改合并上传，网络恢复后重试。加入加密资料库后，凭据随资料库加密传输。") }
                Section("翻译与匹配") {
                    NavigationLink(value:"AI 服务") {
                        LabeledContent("AI 服务",value:aiServices)
                    }
                }
                Section("数据") {
                    NavigationLink("云同步") { CloudSyncView() }
                    NavigationLink { DeliveryView() } label: {
                        LabeledContent("同步记录") { if tracker.deliveryErrorCount > 0 { Text("\(tracker.deliveryErrorCount)").foregroundStyle(.red) } }
                    }
                    NavigationLink("备份与恢复", value:"备份与恢复")
                    NavigationLink(value:"图片缓存") {
                        LabeledContent("图片缓存",value:ByteCountFormatter.string(fromByteCount:Int64(cacheUsage),countStyle:.file) + " / \(cacheLimit) MiB")
                    }
                    NavigationLink("诊断",value:"诊断")
                }
                Section("关于") {
                    NavigationLink("关于与声明",value:"关于与声明")
                }
            Section {
                Button("彻底重置本机",role:.destructive) {
                    resetSeconds = 5
                    showLocalReset = true
                }.disabled(CloudSync.shared.running || authenticating || exportingArchive)
            }
            }
            .accessibilityIdentifier("settings.root")
            .navigationDestination(for: String.self) { route in
                Form {
                    if let service = Catalog(rawValue: route) { platformSettings(service) }
                    else {
                        switch route {
                        case "AI 服务": aiSettings
                        case "备份与恢复": backupSettings
                        case "图片缓存": cacheSettings
                        case "诊断": diagnosticsSettings
                        case "关于与声明": aboutSettings
                        default: EmptyView()
                        }
                    }
                    if authenticating { TQBanner(kind:.info,message:"正在连接",isWorking:true) }
                    if dataNotice == "账号配置已保存" { TQBanner(kind:.success,message:dataNotice) }
                }
                .navigationTitle(Catalog(rawValue: route)?.title ?? route).inlineNavigationTitle()
                .toolbar {
                    if hasChanges(for:route) {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                do { try saveConfiguration(); dataNotice = "账号配置已保存" }
                                catch { self.error = error.localizedDescription }
                            }
                        }
                    }
                    ToolbarItemGroup(placement:.keyboard) {
                        Spacer()
                        Button("完成") { dismissKeyboard() }
                    }
                }
            }
        .disabled(importingArchive || readingArchive)
        .scrollContentBackground(.hidden).background(Color(.systemGroupedBackground)).navigationTitle("设置").inlineNavigationTitle()
        .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { if values != savedValues { leaving = true } else { dismiss() } }.disabled(importingArchive || readingArchive) } }
        }
        .onAppear {
            #if targetEnvironment(simulator) || DEBUG
            if DemoPreview.openSettingsAbout, path.isEmpty { path = ["关于与声明"] }
            #endif
        }
        .interactiveDismissDisabled(values != savedValues || importingArchive || readingArchive)
        .confirmationDialog("账号配置尚未保存",isPresented:$leaving,titleVisibility:.visible) {
            Button("保存并关闭") { do { try saveConfiguration(); dismiss() } catch { self.error = error.localizedDescription } }
            Button("放弃手动修改",role:.destructive) { dismiss() }
            Button("继续编辑",role:.cancel) { }
        }
        .alert("操作未完成",isPresented:Binding(get:{ !error.isEmpty },set:{ if !$0 { error = "" } })) { Button("好") { error = "" } } message: { Text(error) }
        .sheet(isPresented:$traktLogin,onDismiss:{ for key in Credentials.names.filter({ $0.hasPrefix("trakt.") }) { values[key] = Credentials.read(key); savedValues[key] = values[key] } }) {
            TraktDeviceLoginView()
                .frame(idealWidth:520,idealHeight:520).presentationSizing(.fitted)
        }
        .sheet(isPresented:$showLocalReset) {
            VStack(spacing:20) {
                VStack(spacing:10) {
                    Image(systemName:"exclamationmark.triangle.fill")
                        .font(.system(size:42))
                        .foregroundStyle(.red)
                        .padding(.top,8)
                    Text("彻底重置本机？")
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)
                    Text("退出并重新打开后，将清空本机资料库、设置和登录凭据，并退出同步。云端资料会保留。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0)
                VStack(spacing:10) {
                    Button(role:.destructive) {
                        guard resetSeconds == 0, !CloudSync.shared.running else { return }
                        showLocalReset = false
                        resetPending = true
                    } label: {
                        Text(resetSeconds > 0 ? "确认重置（\(resetSeconds) 秒）" : "确认重置")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth:.infinity,minHeight:44)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(.red)
                    .disabled(resetSeconds > 0 || CloudSync.shared.running)

                    Button { showLocalReset = false } label: {
                        Text("取消")
                            .font(.body.weight(.medium))
                            .frame(maxWidth:.infinity,minHeight:44)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                }
            }
            .padding(24)
            .frame(idealWidth:420).presentationSizing(.fitted)
            .presentationDetents([.height(320),.medium])
            .task {
                do {
                    while resetSeconds > 0 {
                        try await Task.sleep(for:.seconds(1))
                        resetSeconds -= 1
                    }
                } catch {}
            }
        }
        .fileExporter(isPresented:$exportFile,document:exportDocument,contentType:diagnosticExport == nil ? .talequbeArchive : .json,defaultFilename:exportName) { result in
            switch result {
            case .success: if let snapshot = diagnosticExport { DiagnosticLog.shared.markExported(snapshot) }
            case .failure(let failure): error = failure.localizedDescription
            }
            diagnosticExport = nil
        }
        .fileImporter(isPresented:Binding(get:{ importFile && ProcessInfo.processInfo.isiOSAppOnMac },set:{ importFile = $0 }),allowedContentTypes:[.talequbeArchive]) { result in
            switch result {
            case .success(let url): beginReadingArchive(url)
            case .failure(let failure):
                archiveReadError = "读取备份失败：" + failure.localizedDescription
                DiagnosticLog.shared.record(component:"archive-import",message:archiveReadError)
            }
        }
        .sheet(isPresented:Binding(get:{ importFile && !ProcessInfo.processInfo.isiOSAppOnMac },set:{ importFile = $0 })) {
            ArchiveFilePicker { url in
                importFile = false
                guard let url else { return }
                beginReadingArchive(url)
            }
        }
        .task(id:tracker.pendingArchiveURL) {
            guard let url = tracker.pendingArchiveURL else { return }
            tracker.pendingArchiveURL = nil
            beginReadingArchive(url)
        }
        .task { cacheUsage = await PosterCache.shared.usage() }
        .task { await PlatformLogin.shared.checkAccounts() }
        .onReceive(NotificationCenter.default.publisher(for:Credentials.didChange).receive(on:RunLoop.main)) { notification in
            guard let key = notification.object as? String, Credentials.names.contains(key), values[key] == savedValues[key] else { return }
            values[key] = Credentials.read(key); savedValues[key] = values[key]
        }
        .onAppear { values = Dictionary(uniqueKeysWithValues:Credentials.names.map { ($0,Credentials.read($0)) }); if values["anilist.token"]?.isEmpty != false { values["anilist.token"] = TokenVault.read() ?? "" }; savedValues = values }

    }
    private func hasChanges(for route:String) -> Bool {
        let keys = Set(values.keys).union(savedValues.keys)
        return keys.contains { key in
            let applies = route == "AI 服务" ? key == "deepseek.key" :
                Catalog(rawValue:route) != nil && key.hasPrefix(route + ".")
            return applies && values[key] != savedValues[key]
        }
    }
    private var aiServices: String {
        !(values["deepseek.key"] ?? "").isEmpty ? "DeepSeek" : "未设置"
    }
    @ViewBuilder private func platformSettings(_ service: Catalog) -> some View {
                    Section {
                        HStack {
                            TQPlatformMark(platform:service,size:44)
                            Text(service.title).font(.title3.bold())
                            Spacer()
                            let state = AccountHealth.shared.states[service]
                            Text(state?.title ?? (values["\(service.rawValue).token"]?.isEmpty == false ? "等待验证" : "未登录"))
                                .font(.caption).foregroundStyle(state == .expired ? Color.red : state == .unavailable ? .orange : .secondary)
                        }
                        if CloudSync.shared.conflictRows.contains(where:{ $0.id == "settings/credential/" + service.rawValue }) {
                            NavigationLink("此账号有同步冲突，选择凭据版本") { CloudSyncView() }.foregroundStyle(.orange)
                        }
                        if AccountHealth.shared.states[service] == .expired {
                            TQBanner(kind:.error,message:"请使用下方登录入口重新授权")
                        }
                        Button("检查 \(service.title) 连接") { Task { await AccountHealth.shared.check(service,force:true,recover:{ try await PlatformLogin.shared.refresh($0) }) } }
                            .disabled(authenticating || (savedValues["\(service.rawValue).token"] ?? "").isEmpty || AccountHealth.shared.states[service] == .checking)
                    }
                    Section("登录") {
                        if service == .anilist {
                            TextField("Client ID",text:$anilistClientID).plainTextInput()
                            Button("登录 AniList") { Task {
                                authenticating = true
                                appStore.error = nil
                                await appStore.login(clientID:anilistClientID)
                                if let token = TokenVault.read(), appStore.error == nil {
                                    values["anilist.token"] = token
                                    savedValues["anilist.token"] = token
                                    do { try Credentials.write("anilist.token",token) } catch { self.error = error.localizedDescription }
                                } else { error = appStore.error ?? "登录未完成" }
                                authenticating = false
                            } }.disabled(anilistClientID.isEmpty || authenticating)
                        } else if service == .trakt || service == .mal {
                            TextField("Client ID",text:value("\(service.rawValue).clientID")).plainTextInput()
                            Button("登录 \(service.title)") { connect(service) }.disabled(authenticating || (values["\(service.rawValue).clientID"] ?? "").isEmpty)
                            Button("刷新登录") { Task {
                                authenticating = true; defer { authenticating = false }
                                do { try await PlatformLogin.shared.refresh(service); reload(service) } catch { self.error = error.localizedDescription }
                            } }.disabled(authenticating || (values["\(service.rawValue).refresh"] ?? "").isEmpty)
                        } else {
                            SecureField(service == .tmdb ? "API Read Access Token" : "Access Token",text:value("\(service.rawValue).token")).plainTextInput()
                            if service == .tmdb {
                                Label((values["tmdb.session"] ?? "").isEmpty ? "评分账号未登录" : "已保存评分会话 · 有效性见连接状态",systemImage:(values["tmdb.session"] ?? "").isEmpty ? "person.crop.circle" : "person.crop.circle.badge.checkmark")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                Button("登录 TMDB 账号") { Task {
                                    authenticating = true; defer { authenticating = false }
                                    do {
                                        let token = values["tmdb.token"] ?? ""
                                        try Credentials.write("tmdb.token",token); savedValues["tmdb.token"] = token
                                        try await PlatformLogin.shared.loginTMDB()
                                        values["tmdb.session"] = Credentials.read("tmdb.session"); savedValues["tmdb.session"] = values["tmdb.session"]
                                        error = ""
                                    } catch { self.error = error.localizedDescription }
                                } }.disabled(authenticating || (values["tmdb.token"] ?? "").isEmpty)
                                if !Credentials.read("tmdb.session").isEmpty {
                                    Button("退出 TMDB 评分账号",role:.destructive) { Task {
                                        authenticating = true; defer { authenticating = false }
                                        do { try await PlatformLogin.shared.logoutTMDB(); values["tmdb.session"] = ""; savedValues["tmdb.session"] = "" }
                                        catch { self.error = error.localizedDescription }
                                    } }.disabled(authenticating)
                                }
                            }
                            if service == .bangumi {
                                Button("验证并登录 Bangumi") { Task {
                                    authenticating = true; defer { authenticating = false }
                                    do { let token = (values["bangumi.token"] ?? "").trimmingCharacters(in:.whitespacesAndNewlines); bangumiAccount = try await CatalogAPI.shared.bangumiViewer(token:token); try Credentials.write("bangumi.token",token); savedValues["bangumi.token"] = token; error = "" }
                                    catch { self.error = error.localizedDescription }
                                } }.disabled(authenticating)
                                if !bangumiAccount.isEmpty { Label("已登录：" + bangumiAccount,systemImage:"checkmark.circle").foregroundStyle(.green) }
                            }
                        }
                    }
                    Section("首次连接") {
                        switch service {
                        case .anilist:
                            Link("创建 AniList 应用",destination:URL(string:"https://anilist.co/settings/developer")!)
                            callbackRow("anishelf://oauth")
                        case .mal:
                            Link("创建 MyAnimeList 应用",destination:URL(string:"https://myanimelist.net/apiconfig")!)
                            callbackRow("anishelf://oauth/mal")
                        case .trakt:
                            Link("创建 Trakt 应用",destination:URL(string:"https://trakt.tv/oauth/applications")!)
                            callbackRow("http://localhost")
                            Text("Redirect URI 填 http://localhost；登录时使用网页设备授权码。").font(.footnote)
                        default:
                            Link("获取 \(service.title) 令牌",destination:URL(string:service == .tmdb ? "https://www.themoviedb.org/settings/api" : "https://next.bgm.tv/demo/access-token")!)
                        }
                    }
                    Section {
                        if [.anilist,.trakt,.mal].contains(service) {
                            DisclosureGroup("手动填写令牌") {
                                SecureField("Access Token",text:value("\(service.rawValue).token")).plainTextInput()
                                if service != .anilist { SecureField("Refresh Token",text:value("\(service.rawValue).refresh")).plainTextInput() }
                            }
                        }
                    } footer: {
                        Text("手动输入的令牌与 API Key 在保存后生效。登录、断开连接和数据操作立即生效。")
                    }
                    Section {
                        if values["\(service.rawValue).token"]?.isEmpty == false {
                            Button("断开 \(service.title)",role:.destructive) {
                                do {
                                    try Credentials.writeValues(["\(service.rawValue).token":"","\(service.rawValue).refresh":""])
                                    if service == .anilist { appStore.logout() }
                                    if service == .tmdb { try Credentials.write("tmdb.session",""); values["tmdb.session"] = ""; savedValues["tmdb.session"] = "" }
                                    reload(service)
                                    Task { await tracker.refreshLibrary(); await tracker.refreshHistory() }
                                } catch { self.error = error.localizedDescription }
                            }
                        }
                    }
    }
    private func callbackRow(_ address:String) -> some View {
        LabeledContent("回调地址") {
            HStack(spacing:8) {
                Text(address).font(.footnote.monospaced()).textSelection(.enabled)
                Button { UIPasteboard.general.string = address } label: {
                    Image(systemName:"doc.on.doc").frame(width:36,height:36).contentShape(.rect)
                }.buttonStyle(.borderless).accessibilityLabel("复制回调地址")
            }
        }
    }
    @State private var revealedKeys: Set<String> = []
    @ViewBuilder private var aiSettings: some View {
                Section { Text("用于查找中文名、翻译简介和匹配平台条目。") }
                Section("DeepSeek") {
                    HStack {
                        if revealedKeys.contains("deepseek") { TextField("API Key",text:value("deepseek.key")).plainTextInput() }
                        else { SecureField("API Key",text:value("deepseek.key")).plainTextInput() }
                        Button {
                            if !revealedKeys.insert("deepseek").inserted { revealedKeys.remove("deepseek") }
                        } label: {
                            Image(systemName:revealedKeys.contains("deepseek") ? "eye.slash" : "eye").frame(width:36,height:36).contentShape(.rect)
                        }.buttonStyle(.borderless).accessibilityLabel("切换 API Key 可见性")
                    }
                }
                AITranslationSettingsSections(apiKeyDraft:values["deepseek.key"] ?? "")
    }
    @ViewBuilder private var backupSettings: some View {
            Section("导出") {
                SecureField("备份密码（可选）",text:$archivePassword).textContentType(.newPassword)
                Button(exportingArchive ? "正在生成备份…" : "导出全部应用数据") {
                    exportingArchive = true
                    Task {
                        defer { exportingArchive = false }
                        do {
                            diagnosticExport = nil; exportName = "Taleqube-complete-backup"
                            var credentials = try Credentials.readValuesChecked(Credentials.names + LibraryImportRecovery.cloudCredentialNames)
                            if let token = try TokenVault.readChecked() { credentials["anilist.token"] = token }
                            exportDocument = LibraryDocument(data:try await tracker.exportApplicationDataAsync(credentials:credentials,password:archivePassword)); exportFile = true
                        } catch { self.error = error.localizedDescription }
                    }
                }.disabled(exportingArchive || importingArchive)
                Text("包含资料库、评分进度、关联、同步队列、译文、观看记录、平台片单、偏好设置、诊断与账号密钥。设置备份密码后加密整个文件；不设密码时包含明文密钥。图片按需重新缓存。").font(.caption).foregroundStyle(.secondary)
            }
            Section("导入") {
                Button(readingArchive ? "正在读取备份…" : importingArchive ? "正在导入…" : "导入应用数据") { importFile = true }.disabled(importingArchive || readingArchive)

                if readingArchive { ProgressView("正在读取并检查备份…") }
            }
            if pendingArchive != nil {
                Section("确认导入应用数据") {
                    Text(importSummary).font(.callout)
                    if pendingArchive.map(LibraryArchive.isEncrypted) == true { SecureField("备份密码",text:$importPassword) }
                    Button("取消",role:.cancel) { pendingArchive = nil; importPassword = "" }
                    Button("导入",role:.destructive) {
                        guard let data = pendingArchive else { return }
                        guard !CloudSync.shared.running else { error = "请等待云同步完成后再导入"; return }
                        pendingArchive = nil
                        importingArchive = true
                        CloudSync.shared.importingBackup = true
                        Task {
                            defer { importingArchive = false; CloudSync.shared.importingBackup = false; importPassword = "" }
                        do {
                            let previousToken = try TokenVault.readChecked()
                            do {
                                try await tracker.importApplicationDataAsync(data,password:importPassword,writeCredential:{ values in
                                    try Credentials.writeValues(values)
                                    if let value = values["anilist.token"] {
                                        if value.isEmpty { try TokenVault.delete() } else { try TokenVault.write(value) }
                                    }
                                })
                            } catch {
                                do { if let previousToken { try TokenVault.write(previousToken) } else { try TokenVault.delete() } }
                                catch { throw APIError.message("导入失败，AniList 登录信息恢复失败：" + error.localizedDescription) }
                                throw error
                            }
                            CloudSync.shared.reloadAfterImport(tracker)
                            values = Dictionary(uniqueKeysWithValues:Credentials.names.map { ($0,Credentials.read($0)) }); savedValues = values
                            Task { await appStore.restore(); try? await PosterCache.shared.setLimit(megabytes:cacheLimit); cacheUsage = await PosterCache.shared.usage() }
                            dataNotice = "应用数据已导入"
                        } catch { self.error = error.localizedDescription }
                        }
                    }
                }
            }
            if !archiveReadError.isEmpty { TQBanner(kind:.error,message:archiveReadError) }
            if !dataNotice.isEmpty { TQBanner(kind:.success,message:dataNotice) }

    }
    @ViewBuilder private var cacheSettings: some View {
            Section("图片缓存") {
                LabeledContent("已使用",value:ByteCountFormatter.string(fromByteCount:Int64(cacheUsage),countStyle:.file))
                Picker("缓存上限",selection:$cacheLimit) {
                    Text("不缓存").tag(0)
                    ForEach(Array(Set([128,256,512,1024,2048,4096,cacheLimit])).filter { $0 > 0 }.sorted(),id:\.self) { value in
                        Text("\(value) MiB").tag(value)
                    }
                }
                .onChange(of:cacheLimit) { _,value in Task {
                    managingCache = true; defer { managingCache = false }
                    do { try await PosterCache.shared.setLimit(megabytes:value); cacheUsage = await PosterCache.shared.usage() }
                    catch { self.error = error.localizedDescription }
                } }
                Button("清理全部图片缓存",role:.destructive) { Task {
                    managingCache = true; defer { managingCache = false }
                    do { try await PosterCache.shared.clear(); cacheUsage = await PosterCache.shared.usage() }
                    catch { self.error = error.localizedDescription }
                } }.disabled(managingCache)
                Text("封面、背景、剧照和剧集图片共用此上限，空间不足时优先清理最久未使用的图片。").font(.caption).foregroundStyle(.secondary)
            }

    }
    @ViewBuilder private var diagnosticsSettings: some View {
            Section("诊断") {
                Button("导出最近错误与警告") {
                    do { let snapshot = DiagnosticLog.shared.prepareExport(); exportDocument = LibraryDocument(data:try snapshot.data()); diagnosticExport = snapshot; exportName = "Taleqube-diagnostics"; exportFile = true }
                    catch { self.error = error.localizedDescription }
                }
                Text("仅导出上次成功导出之后、且最近 24 小时内的错误与警告。取消导出不会清除记录。").font(.caption).foregroundStyle(.secondary)
            }

    }
    private var appVersionLabel: String {
        let short = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.2.0"
        let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }
    @ViewBuilder private var aboutSettings: some View {
            Section("应用信息") {
                HStack(spacing:12) {
                    Image("BrandMark").resizable().scaledToFit().frame(width:44,height:44)
                    VStack(alignment:.leading,spacing:2) {
                        Text("Taleqube").font(.headline)
                        Text("版本 \(appVersionLabel)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(.rect)
                .onTapGesture {
                    aboutVersionTaps += 1
                    if aboutVersionTaps >= 5 { showExtendedCatalogControl = true }
                }
                Text("开源协议：Apache License 2.0。本应用为纯本地优先客户端，不运营开发者服务器，不集成第三方统计或广告 SDK。").font(.caption).foregroundStyle(.secondary)
            }
            Section("数据源归属与免责声明") {
                HStack(alignment:.top,spacing:10) {
                    TQPlatformMark(platform:.tmdb,size:24)
                    Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                        .font(.caption)
                }
                HStack(alignment:.top,spacing:10) {
                    TQPlatformMark(platform:.trakt,size:24)
                    Text("Taleqube uses Trakt but is not endorsed or certified by Trakt.")
                        .font(.caption)
                }
                Text("Taleqube 为独立开源项目，与 TMDB、Trakt、AniList、Bangumi、MyAnimeList、Infuse（Firecore）、DeepSeek、七牛云及 Apple 均无官方隶属、合作或背书关系。Infuse 入口仅跳转至设备已安装的 Infuse 详情页，不提供媒体文件。").font(.caption).foregroundStyle(.secondary)
            }
            Section("数据与 AI 直连说明") {
                Text("所有平台账号、AI Key 与 S3 密钥均由用户自行配置并存放于本机钥匙串。触发 AI 翻译或跨平台匹配时，设备将所选作品资料及跨平台映射所需进度直接发送至您配置的 AI 服务。").font(.caption).foregroundStyle(.secondary)
            }
            Section("随附文档与许可") {
                NavigationLink("隐私说明（PRIVACY.md）") { BundledDocumentView(title:"隐私说明",resource:"PRIVACY",extension:"md") }
                NavigationLink("第三方说明（THIRD_PARTY_NOTICES.md）") { BundledDocumentView(title:"第三方说明",resource:"THIRD_PARTY_NOTICES",extension:"md") }
                NavigationLink("开源许可（LICENSE）") { BundledDocumentView(title:"Apache License 2.0",resource:"LICENSE",extension:nil) }
                NavigationLink("版权声明（NOTICE）") { BundledDocumentView(title:"NOTICE",resource:"NOTICE",extension:nil) }
            }
            if showExtendedCatalogControl || extendedCatalog {
                Section("高级检索偏好") {
                    Toggle("扩展目录检索",isOn:$extendedCatalog)
                    Text("默认仅检索常规公开目录；开启后将向已配置数据源请求完整目录。").font(.caption).foregroundStyle(.secondary)
                }
            }
    }
    @MainActor private func beginReadingArchive(_ url:URL) {
        guard !readingArchive && !importingArchive else { return }
        path = ["备份与恢复"]
        pendingArchive = nil
        archiveReadError = ""
        dataNotice = ""
        readingArchive = true
        Task { await readArchive(url) }
    }

    @MainActor private func readArchive(_ url:URL) async {
        defer { readingArchive = false }
        do {
            let data = try await Task.detached(priority:.userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let coordinator = NSFileCoordinator()
                var coordinationError:NSError?
                var result:Result<Data,Error>?
                coordinator.coordinate(readingItemAt:url,options:[],error:&coordinationError) { readableURL in
                    result = Result { try Data(contentsOf:readableURL,options:.mappedIfSafe) }
                }
                if let coordinationError { throw coordinationError }
                guard let result else { throw APIError.message("无法读取所选备份文件") }
                let data = try result.get()
                _ = try LibraryArchive.version(data)
                return data
            }.value
            importSummary = "将恢复备份中的资料库、偏好、凭据和同步队列。备份中的云连接恢复后需手动启用。"
            importPassword = ""; pendingArchive = data
        } catch {
            archiveReadError = "读取备份失败：" + error.localizedDescription
            DiagnosticLog.shared.record(component:"archive-import",message:archiveReadError)
        }
    }

    private func saveConfiguration() throws {
        let previous = try Credentials.readValuesChecked(Credentials.names)
        let previousAniList = try TokenVault.readChecked()
        do {
            let changes = values.filter { $0.value != savedValues[$0.key] }.mapValues { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            try Credentials.writeValues(changes)
            if let token = changes["anilist.token"] {
                if token.isEmpty { try TokenVault.delete() } else { try TokenVault.write(token) }
            }
            values = Dictionary(uniqueKeysWithValues:try Credentials.names.map { ($0,try Credentials.readChecked($0)) }); savedValues = values
            Task { await appStore.restore() }
        } catch {
            var rollbackErrors: [String] = []
            for group in Dictionary(grouping:previous.keys,by:{ String($0.split(separator:".")[0]) }).values {
                do { try Credentials.writeValues(previous.filter { group.contains($0.key) }) }
                catch { rollbackErrors.append(contentsOf:group) }
            }
            do { if let previousAniList { try TokenVault.write(previousAniList) } else { try TokenVault.delete() } }
            catch { rollbackErrors.append("AniList 登录令牌") }
            if !rollbackErrors.isEmpty { throw APIError.message("配置保存失败，以下项目恢复失败：" + rollbackErrors.joined(separator:"、")) }
            throw error
        }
    }
    private func value(_ key:String) -> Binding<String> {
        Binding(get:{ values[key] ?? "" },set:{ values[key] = $0 })
    }
    private func reload(_ service:Catalog) {
        for key in Credentials.names where key.hasPrefix(service.rawValue + ".") { values[key] = Credentials.read(key); savedValues[key] = values[key] }
    }
    private func connect(_ service:Catalog) {
        do {
            let key = "\(service.rawValue).clientID"
            try Credentials.write(key,(values[key] ?? "").trimmingCharacters(in:.whitespacesAndNewlines))
            if service == .trakt { traktLogin = true }
            else { Task {
                authenticating = true; defer { authenticating = false }
                do { try await PlatformLogin.shared.login(service); reload(service) } catch { self.error = error.localizedDescription }
            } }
        } catch { self.error = error.localizedDescription }
    }
    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
    }

}

extension UTType { static let talequbeArchive = UTType(exportedAs:LibraryArchive.typeIdentifier,conformingTo:.data) }

private struct ArchiveFilePicker: UIViewControllerRepresentable {
    var onSelection:(URL?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onSelection:onSelection) }
    func makeUIViewController(context:Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes:[.talequbeArchive],asCopy:true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller:UIDocumentPickerViewController,context:Context) {}
    final class Coordinator:NSObject,UIDocumentPickerDelegate {
        let onSelection:(URL?) -> Void
        init(onSelection:@escaping(URL?) -> Void) { self.onSelection = onSelection }
        private var completed = false
        func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]) {
            guard !completed else { return }; completed = true
            onSelection(urls.first)
        }
        func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController) {
            guard !completed else { return }; completed = true
            onSelection(nil)
        }
    }
}

struct LibraryDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.talequbeArchive] }
    var data: Data = Data()
    init(data:Data = Data()) { self.data = data }
    init(configuration:ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}

struct TraktDeviceLoginView:View {
    @Environment(\.dismiss) private var dismiss
    @State private var code:PlatformLogin.DeviceCode?
    @State private var error = ""
    var body:some View {
        NavigationStack {
            Form {
                if let code {
                    Section("Trakt 授权码") {
                        Text(code.user_code)
                            .font(.system(size:36,weight:.bold,design:.monospaced)).tracking(4)
                            .textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.center)
                            .padding(.vertical,10)
                        Button("复制授权码",systemImage:"doc.on.doc") { UIPasteboard.general.string = code.user_code }
                        Link(destination:code.verification_url) {
                            Label("打开 Trakt 授权网页",systemImage:"safari")
                        }
                        Text("在网页输入授权码并允许访问，完成后返回 Taleqube。授权成功后此窗口会自动关闭。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if error.isEmpty {
                    HStack { ProgressView(); Text(code == nil ? "正在获取授权码…" : "等待 Trakt 授权…") }
                } else { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("登录 Trakt")
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
        }
        .presentationDetents([.medium])
        .task {
            do {
                try await PlatformLogin.shared.loginTrakt { code = $0 }
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
        }
    }
}

private struct AITranslationSettingsSections: View {
    let apiKeyDraft: String

    @State private var settings = TranslationSettings.shared
    @State private var usage = TranslationUsageTracker.shared
    @State private var isTesting = false
    @State private var testStatusMessage: String?
    @State private var testSucceeded = false
    @State private var showAdvanced = false
    @State private var cacheEntryCount = 0
    @State private var showClearCacheConfirm = false

    private var effectiveAPIKey: String {
        let draft = apiKeyDraft.trimmingCharacters(in:.whitespacesAndNewlines)
        return draft.isEmpty ? (settings.hasAPIKey ? "configured" : "") : draft
    }

    var body: some View {
        @Bindable var bindableSettings = settings

        Group {
            Section {
                Toggle(isOn:$bindableSettings.isEnabled) {
                    Label("启用 AI 翻译",systemImage:"translate")
                }

                Button {
                    runConnectionTest()
                } label: {
                    HStack {
                        Label("测试连接",systemImage:"bolt.horizontal.circle")
                        Spacer()
                        if isTesting {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .disabled(isTesting || effectiveAPIKey.isEmpty)

                if let testStatusMessage {
                    HStack(spacing:8) {
                        Image(systemName:testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(testSucceeded ? .green : .orange)
                        Text(testStatusMessage)
                            .font(.footnote)
                            .foregroundStyle(testSucceeded ? Color.secondary : Color.orange)
                    }
                }

                DisclosureGroup("高级翻译接口与并发设置",isExpanded:$showAdvanced) {
                    VStack(alignment:.leading,spacing:4) {
                        Text("Base URL（兼容 OpenAI 协议）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField(TranslationConfigSnapshot.defaultBaseURL,text:$bindableSettings.baseURL)
                            .plainTextInput()
                            .keyboardType(.URL)
                            .font(.callout.monospaced())
                    }
                    .padding(.vertical,2)

                    VStack(alignment:.leading,spacing:4) {
                        Text("模型名称")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField(TranslationConfigSnapshot.defaultModel,text:$bindableSettings.model)
                            .plainTextInput()
                            .font(.callout.monospaced())
                    }
                    .padding(.vertical,2)

                    Stepper(value:$bindableSettings.maxConcurrency,in:TranslationConfigSnapshot.minAllowedConcurrency...TranslationConfigSnapshot.maxAllowedConcurrency) {
                        HStack {
                            Text("最大并发请求数")
                            Spacer()
                            Text("\(settings.maxConcurrency)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }

                    Button("恢复默认参数") {
                        settings.resetAdvancedDefaults()
                    }
                    .foregroundStyle(.secondary)
                }
            } header: {
                Text("AI 翻译引擎")
            } footer: {
                if let broken = settings.circuitBrokenMessage {
                    Text("⚠️ \(broken)")
                        .foregroundStyle(.orange)
                } else {
                    Text("默认复用上方 DeepSeek API Key，支持流式批量翻译、长简介分块与本地持久化缓存。")
                }
            }

            Section {
                usageStatsCardGrid
                    .listRowInsets(EdgeInsets(top:6,leading:0,bottom:6,trailing:0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } header: {
                Text("翻译用量统计")
            }

            Section {
                HStack {
                    Label("本地译文缓存",systemImage:"internaldrive")
                    Spacer()
                    Text("\(cacheEntryCount) 条")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Button(role:.destructive) {
                    showClearCacheConfirm = true
                } label: {
                    Label("清空翻译缓存",systemImage:"trash")
                }

                Button {
                    usage.reset()
                } label: {
                    Label("重置用量统计",systemImage:"arrow.counterclockwise")
                }
                .foregroundStyle(.secondary)
            } header: {
                Text("译文缓存管理")
            } footer: {
                Text("译文缓存跨模型共享，二次打开同一作品或常见标签零延迟、零 Token 消耗。")
            }
        }
        .task {
            cacheEntryCount = await TranslationService.shared.cacheEntryCount()
        }
        .onChange(of:apiKeyDraft) { _,_ in
            testStatusMessage = nil
        }
        .confirmationDialog("清空所有本地翻译缓存？",isPresented:$showClearCacheConfirm,titleVisibility:.visible) {
            Button("清空缓存",role:.destructive) {
                Task {
                    await TranslationService.shared.clearCache()
                    cacheEntryCount = await TranslationService.shared.cacheEntryCount()
                }
            }
            Button("取消",role:.cancel) {}
        }
    }

    private func runConnectionTest() {
        isTesting = true
        testStatusMessage = nil
        let overrideKey = apiKeyDraft.trimmingCharacters(in:.whitespacesAndNewlines)
        Task {
            do {
                let res = try await TranslationService.shared.testConnection(apiKeyOverride:overrideKey.isEmpty ? nil : overrideKey)
                testSucceeded = true
                testStatusMessage = "连接成功 · \(res.latencyMs) ms · \(res.model)（「\(res.sampleOutput)」）"
            } catch let err as TranslationClientError {
                testSucceeded = false
                switch err {
                case .unauthorized(_,let msg):
                    testStatusMessage = "鉴权失败：\(msg)"
                case .rateLimited:
                    testStatusMessage = "请求过于频繁（HTTP 429），请稍后再试"
                case .invalidConfiguration(let msg):
                    testStatusMessage = msg
                case .contentFiltered(let msg):
                    testStatusMessage = "内容审核拦截：\(msg)"
                case .transientNetwork(let msg):
                    testStatusMessage = "网络错误：\(msg)"
                case .invalidResponse(let msg):
                    testStatusMessage = "响应解析失败：\(msg)"
                }
            } catch {
                testSucceeded = false
                testStatusMessage = "连接失败：\(error.localizedDescription)"
            }
            isTesting = false
        }
    }

    private var usageStatsCardGrid: some View {
        let columns = [
            GridItem(.flexible(),spacing:10),
            GridItem(.flexible(),spacing:10),
        ]
        return LazyVGrid(columns:columns,spacing:10) {
            UsageStatCard(
                title:"累计 Token",
                value:formatNumber(usage.totalTokens),
                subtitle:"已请求 \(formatNumber(usage.apiRequests)) 次",
                symbol:"sparkles",
                tint:.blue
            )
            UsageStatCard(
                title:"输入 / 输出",
                value:formatNumber(usage.promptTokens),
                subtitle:"输出 \(formatNumber(usage.completionTokens))",
                symbol:"arrow.left.arrow.right.circle.fill",
                tint:.indigo
            )
            UsageStatCard(
                title:"前缀缓存命中",
                value:"\(usage.prefixCacheHitRatePercent)%",
                subtitle:"命中 \(formatNumber(usage.promptCacheHitTokens))",
                symbol:"bolt.circle.fill",
                tint:.teal
            )
            UsageStatCard(
                title:"本地零费命中",
                value:formatNumber(usage.localCacheHits),
                subtitle:"0 Token 消耗",
                symbol:"checkmark.seal.fill",
                tint:.green
            )
        }
    }

    private func formatNumber(_ value:Int) -> String {
        if value >= 1_000_000 {
            return String(format:"%.2fM",Double(value) / 1_000_000.0)
        }
        if value >= 10_000 {
            return String(format:"%.1fK",Double(value) / 1_000.0)
        }
        return "\(value)"
    }
}

private struct UsageStatCard: View {
    let title: String
    let value: String
    let subtitle: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:6) {
                Image(systemName:symbol)
                    .font(.system(size:13,weight:.semibold))
                    .foregroundStyle(tint)
                    .frame(width:24,height:24)
                    .background(tint.opacity(0.14),in:RoundedRectangle(cornerRadius:7,style:.continuous))

                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(value)
                .font(.system(size:22,weight:.bold,design:.rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(.horizontal,13)
        .padding(.vertical,12)
        .background(
            Color(uiColor:.secondarySystemGroupedBackground),
            in:RoundedRectangle(cornerRadius:16,style:.continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius:16,style:.continuous)
                .strokeBorder(Color(uiColor:.separator).opacity(0.18),lineWidth:0.5)
        )
    }
}

private struct BundledDocumentView: View {
    let title: String
    let resource: String
    let `extension`: String?

    private var text: String {
        if let url = Bundle.main.url(forResource:resource,withExtension:`extension`),
           let content = try? String(contentsOf:url,encoding:.utf8) {
            return content
        }
        return "当前构建未包含 \(resource)\(`extension`.map { ".\($0)" } ?? "") 文档，请前往项目开源仓库查看完整内容。"
    }

    var body: some View {
        ScrollView {
            Text(text)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth:.infinity,alignment:.leading)
                .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(title)
        .inlineNavigationTitle()
    }
}
