import AppKit
import SwiftUI

private enum Palette {
    static let accent = Color(red: 0.12, green: 0.47, blue: 0.40)
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let muted = Color.secondary
}

private func ruleTitle(_ rule: WhitelistRule) -> String {
    if let firstApp = rule.match.apps.first, rule.match.apps.count == 1 {
        return URL(fileURLWithPath: firstApp).deletingPathExtension().lastPathComponent
    }
    return rule.name.isEmpty ? (rule.match.domainSuffixes.first ?? rule.match.domains.first ?? "自訂規則") : rule.name
}

private func ruleSubtitle(_ rule: WhitelistRule) -> String {
    let destinations = rule.match.domainSuffixes + rule.match.domains + rule.match.ipCIDRs
    let programs = rule.match.apps.count + rule.match.processNames.count
    if !destinations.isEmpty {
        let summary = destinations.prefix(2).joined(separator: "、") + (destinations.count > 2 ? " 等 \(destinations.count) 個目的地" : "")
        return programs > 0 ? "只限 \(summary)" : "所有 App · \(summary)"
    }
    return programs > 1 ? "\(programs) 個 App／程序的所有連線" : "所有網站與連線"
}

struct RouteBarSettings: View {
    @ObservedObject var model: AppModel
    @State private var editingRule: WhitelistRule?
    @State private var editingGroup: RuleGroup?
    @State private var search = ""
    private let sections = [
        ("白名單", "line.3.horizontal.decrease.circle"),
        ("群組", "square.stack.3d.up"),
        ("VPN 出口", "network"),
        ("連線設定", "slider.horizontal.3"),
        ("活動記錄", "waveform.path")
    ]
    private let subtitles = [
        "決定哪些 App 與網站使用群組設定或單獨選擇出口。",
        "將多個 App 與網站歸入群組，共用同一個連線設定。",
        "管理你的 WireGuard 連線出口；刪除使用中的出口會自動轉為直連。",
        "設定其餘流量與 DNS 的連線方式。",
        "查看分流服務的狀態與連線日誌。"
    ]

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 24)
                if !model.vpn.hasAuthorization {
                    authorizationBanner.padding(.horizontal, 32).padding(.bottom, 18)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        switch SettingsSection(rawValue: model.selectedSection) ?? .whitelist {
                        case .groups:
                            GroupsSectionView(
                                model: model,
                                createGroup: { editingGroup = RuleGroup(name: "", via: model.document.preferredExit?.id ?? "direct") },
                                editGroup: { editingGroup = $0 },
                                editRule: { editingRule = $0 },
                                addWebsiteToGroup: { groupID in editingRule = WhitelistRule(name: "", via: "direct", groupID: groupID) }
                            )
                        case .exits:
                            exits
                        case .connection:
                            ConnectionSettings(model: model)
                        case .activity:
                            ActivityView(controller: model.vpn)
                        case .whitelist:
                            whitelist
                        }
                    }.padding(.horizontal, 32).padding(.bottom, 32)
                }
            }
            .background(Palette.canvas)
            .sheet(item: $editingGroup) { group in
                GroupEditor(model: model, group: group)
            }
        }
        .frame(minWidth: 920, minHeight: 660)
        .tint(Palette.accent)
        .sheet(item: $editingRule) { rule in
            RuleEditor(model: model, rule: rule)
        }
        .alert("未能完成操作", isPresented: Binding(get: { model.error != nil && editingRule == nil && editingGroup == nil }, set: { if !$0 { model.error = nil } })) {
            Button("知道了", role: .cancel) { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var authorizationBanner: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "lock.shield").font(.system(size: 20)).foregroundStyle(Palette.accent)
            VStack(alignment: .leading, spacing: 5) {
                Text(model.vpn.isAuthorizing ? "等待本次 App 授權" : "授權後即可控制 VPN")
                    .font(.system(size: 12, weight: .semibold))
                Text(model.vpn.backendAvailable ? (model.vpn.authorizationMessage.isEmpty ? "開啟 App 時授權一次；取消後仍可編輯白名單與群組。" : model.vpn.authorizationMessage) : "網絡服務未齊備，請重新安裝 RouteBar。")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            if model.vpn.isAuthorizing { ProgressView().controlSize(.small) }
            else {
                Button("授權本次開啟") { model.vpn.requestAuthorization() }
                    .disabled(!model.vpn.backendAvailable)
            }
        }.padding(14).background(Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
    }

    private func sectionBadgeCount(_ index: Int) -> Int? {
        switch index {
        case 0: return model.document.rules.count
        case 1: return model.document.groups.count
        case 2: return model.document.profiles.count
        default: return nil
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.branch").font(.system(size: 22, weight: .semibold)).foregroundStyle(Palette.accent)
                Text("RouteBar").font(.system(size: 21, weight: .semibold, design: .rounded))
            }.padding(.horizontal, 24).padding(.top, 49).padding(.bottom, 40)
            Text("工作空間").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary).padding(.horizontal, 25).padding(.bottom, 12)
            ForEach(sections.indices, id: \.self) { index in
                Button { model.selectedSection = index } label: {
                    HStack(spacing: 11) {
                        Image(systemName: sections[index].1).font(.system(size: 15)).frame(width: 19)
                        Text(sections[index].0).font(.system(size: 13, weight: model.selectedSection == index ? .semibold : .regular))
                        Spacer()
                        if let count = sectionBadgeCount(index) {
                            Text("\(count)").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        }
                    }.foregroundStyle(model.selectedSection == index ? Palette.accent : Color.primary.opacity(0.72))
                        .padding(.horizontal, 13).padding(.vertical, 12)
                        .background(model.selectedSection == index ? Palette.accent.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.horizontal, 12).padding(.bottom, 4)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Circle().fill(model.vpn.status == .connected ? Palette.accent : Color.secondary.opacity(0.45)).frame(width: 6, height: 6)
                    Text(model.vpn.status == .connected ? "分流服務運行中" : model.vpn.statusTitle).font(.system(size: 11, weight: .medium))
                }
                Text("只連接你選擇的流量。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card.opacity(0.65), in: RoundedRectangle(cornerRadius: 10)).padding(14)
        }.frame(width: 206).background(Color.primary.opacity(0.025))
    }

    private var header: some View {
        let clamped = min(max(model.selectedSection, 0), sections.count - 1)
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 7) {
                Text(sections[clamped].0).font(.system(size: 27, weight: .semibold))
                Text(subtitles[clamped])
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            if model.vpn.hasAuthorization {
                Label("本次已授權", systemImage: "lock.open").font(.system(size: 10)).foregroundStyle(.secondary).padding(.trailing, 7)
            }
            if model.isBusy || model.vpn.isPreparing { ProgressView().controlSize(.small) }
            Button {
                if model.vpn.isActive { model.vpn.disconnect() } else { model.connect() }
            } label: {
                Label(model.vpn.isActive ? "中斷連線" : "連線", systemImage: "power")
                    .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 6)
            }.buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(model.vpn.isPreparing || model.vpn.isTerminating || model.isBusy || !model.vpn.hasAuthorization || (!model.vpn.isActive && !model.canConnect))
        }
    }

    private var whitelist: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 18) {
                Image(systemName: "arrow.triangle.branch").font(.system(size: 26, weight: .light))
                    .foregroundStyle(Palette.accent).frame(width: 54, height: 54)
                    .background(Palette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 7) {
                    Text(model.document.defaultVia == "direct" ? "白名單經指定出口，其餘保持直連" : "按白名單決定每條連線的出口")
                        .font(.system(size: 16, weight: .semibold))
                    Text("\(model.document.rules.filter(\.enabled).count) 條規則已啟用  ·  \(model.document.groups.count) 個群組  ·  \(model.document.profiles.count) 個 VPN 出口")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Text("由上至下匹配，第一條符合的規則生效。已加入群組的項目會自動使用群組出口，未加入群組則可單獨選擇。")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(Palette.accent.opacity(0.12), lineWidth: 1))

            if model.hasUnappliedChanges && model.vpn.serviceLoaded {
                UnappliedChangesBanner(model: model)
            }

            if model.document.profiles.isEmpty && !model.document.rules.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "network").foregroundStyle(Palette.accent)
                    Text("目前沒有已儲存的 VPN 出口，所有群組與規則已設為直連。匯入 WireGuard 設定檔後即可選擇 VPN 連線。")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Button("匯入 WireGuard") { model.chooseProfile() }.disabled(model.editingLocked)
                }.padding(13).background(Palette.card, in: RoundedRectangle(cornerRadius: 10))
            }

            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.tertiary)
                    TextField("搜尋白名單或群組", text: $search).textFieldStyle(.plain)
                }.font(.system(size: 12)).padding(9).frame(maxWidth: 230)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 8))
                Spacer()
                Button { model.openSettings(.groups) } label: { Label("管理群組", systemImage: "square.stack.3d.up") }
                Button { model.addApplications() } label: { Label("加入 App", systemImage: "plus") }
                    .disabled(model.editingLocked)
                Button {
                    editingRule = WhitelistRule(name: "", via: model.document.preferredExit?.id ?? "direct")
                } label: { Label("加入網站", systemImage: "globe") }
                    .disabled(model.editingLocked)
            }

            if model.document.rules.isEmpty && model.document.profiles.isEmpty {
                emptyState(icon: "network", title: "先加入一個 VPN 出口", detail: "匯入 WireGuard 設定檔，再透過群組或單獨規則選擇需要使用 VPN 的 App 與網站。", buttonTitle: "匯入 VPN 出口") {
                    model.chooseProfile()
                }
            } else if model.document.rules.isEmpty {
                emptyState(icon: "app.badge.checkmark", title: "你的白名單，由你決定", detail: "可加入整個 App 或指定網站；歸入群組即可共用連線設定，不入群組則單獨選擇出口。", buttonTitle: "加入 App") {
                    model.addApplications()
                }
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("應用程式與網站")
                        Spacer()
                        Text("群組／出口").frame(width: 170, alignment: .leading)
                        Text("啟用").frame(width: 65)
                    }.font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary).padding(.horizontal, 18).padding(.bottom, 11)
                    let visible = model.document.rules.filter { rule in
                        guard !search.isEmpty else { return true }
                        let groupName = model.document.group(for: rule)?.name ?? ""
                        let haystack = ([rule.name, groupName] + rule.match.apps + rule.match.domains + rule.match.domainSuffixes).joined(separator: " ")
                        return haystack.localizedCaseInsensitiveContains(search)
                    }
                    if visible.isEmpty { Text("沒有符合搜尋的規則").foregroundStyle(.secondary).padding(35) }
                    ForEach(visible) { rule in
                        RuleRow(model: model, rule: rule, edit: { editingRule = rule })
                        if rule.id != visible.last?.id { Divider().padding(.leading, 76) }
                    }
                }.padding(.vertical, 15).background(Palette.card, in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.primary.opacity(0.055), lineWidth: 1))
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle")
                Text("App 規則包含其內置 helper。網站規則依賴 DNS 及連線辨識；App 自帶加密 DNS 時可能無法辨識。")
                    .fixedSize(horizontal: false, vertical: true)
            }.font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func emptyState(icon: String, title: String, detail: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 30, weight: .light)).foregroundStyle(Palette.accent).padding(.bottom, 5)
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
            Button(buttonTitle, action: action).padding(.top, 5).disabled(model.editingLocked)
        }.frame(maxWidth: .infinity).padding(.vertical, 42).background(Palette.card, in: RoundedRectangle(cornerRadius: 13))
    }

    private var exits: some View {
        VStack(alignment: .leading, spacing: 18) {
            if model.hasUnappliedChanges && model.vpn.serviceLoaded {
                UnappliedChangesBanner(model: model)
            }
            HStack {
                Text("\(model.document.profiles.count) 個已儲存出口").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button { model.chooseProfile() } label: { Label("匯入 WireGuard", systemImage: "plus") }.disabled(model.editingLocked)
            }
            ForEach(model.document.profiles) { exit in
                ExitCard(model: model, exit: exit)
            }
            if model.document.profiles.isEmpty {
                emptyState(icon: "network", title: "加入你的 VPN", detail: "選擇供應商提供的 WireGuard .conf 設定檔。", buttonTitle: "匯入 VPN 出口") { model.chooseProfile() }
            }
            Text("預設出口用於新加入的單獨項目。即使出口正在被群組或規則使用，仍可直接刪除，相關群組與項目會自動跳往「直連」。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Divider().padding(.top, 10)
            HStack {
                Text("已有分流設定？").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button("匯入設定…") { model.importConfiguration() }.disabled(model.editingLocked)
            }
        }
    }
}

private struct UnappliedChangesBanner: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack {
            Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Palette.accent)
            Text("設定已儲存，按「套用變更」後更新目前連線。重啟服務會短暫中斷現有連線。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Button("套用變更") { model.applyChanges() }.disabled(model.editingLocked || !model.vpn.hasAuthorization)
        }.padding(13).background(Palette.card, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct GroupsSectionView: View {
    @ObservedObject var model: AppModel
    let createGroup: () -> Void
    let editGroup: (RuleGroup) -> Void
    let editRule: (WhitelistRule) -> Void
    let addWebsiteToGroup: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 18) {
                Image(systemName: "square.stack.3d.up").font(.system(size: 25, weight: .light))
                    .foregroundStyle(Palette.accent).frame(width: 54, height: 54)
                    .background(Palette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 7) {
                    Text("群組統一管理連線設定")
                        .font(.system(size: 16, weight: .semibold))
                    let groupedCount = model.document.rules.filter { model.document.group(for: $0) != nil }.count
                    let standaloneCount = model.document.rules.count - groupedCount
                    Text("\(model.document.groups.count) 個群組  ·  \(groupedCount) 個群組項目  ·  \(standaloneCount) 個單獨項目")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Text("屬於群組的 App 與網站會自動跟隨群組設定連線；未加入任何群組的項目則在白名單單獨選擇出口。")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(Palette.accent.opacity(0.12), lineWidth: 1))

            if model.hasUnappliedChanges && model.vpn.serviceLoaded {
                UnappliedChangesBanner(model: model)
            }

            HStack {
                Text("\(model.document.groups.count) 個群組").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button(action: createGroup) { Label("新增群組", systemImage: "plus") }
                    .disabled(model.editingLocked)
            }

            if model.document.groups.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "square.stack.3d.up").font(.system(size: 30, weight: .light)).foregroundStyle(Palette.accent).padding(.bottom, 5)
                    Text("尚未建立任何群組").font(.system(size: 17, weight: .semibold))
                    Text("新增群組並指定連線出口，之後把 App 或網站放入群組即可一次過切換連線設定。")
                        .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
                    Button("新增群組", action: createGroup).padding(.top, 5).disabled(model.editingLocked)
                }.frame(maxWidth: .infinity).padding(.vertical, 42).background(Palette.card, in: RoundedRectangle(cornerRadius: 13))
            } else {
                ForEach(model.document.groups) { group in
                    GroupCard(
                        model: model,
                        group: group,
                        editGroup: { editGroup(group) },
                        editRule: editRule,
                        addWebsite: { addWebsiteToGroup(group.id) }
                    )
                }
            }
        }
    }
}

private struct GroupCard: View {
    @ObservedObject var model: AppModel
    let group: RuleGroup
    let editGroup: () -> Void
    let editRule: (WhitelistRule) -> Void
    let addWebsite: () -> Void
    @State private var renaming = false
    @State private var name = ""
    @State private var removing = false

    private var members: [WhitelistRule] {
        model.document.rules.filter { $0.groupID == group.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 15) {
                Image(systemName: "square.stack.3d.up").font(.system(size: 21, weight: .light)).foregroundStyle(Palette.accent)
                    .frame(width: 46, height: 46).background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(group.name).font(.system(size: 15, weight: .semibold))
                        if group.via == "direct" {
                            Text("直連").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                    }
                    Text("\(members.count) 個項目（\(members.filter(\.enabled).count) 個啟用）")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Text("連線出口").font(.system(size: 11)).foregroundStyle(.secondary)
                    Picker("群組出口", selection: Binding(get: { group.via }, set: { model.setGroupVia(group.id, via: $0) })) {
                        ForEach(model.document.profiles) { exit in Text(exit.name).tag(exit.id) }
                        Text("直連").tag("direct")
                    }.labelsHidden().frame(width: 150)
                }
                Menu {
                    Button("編輯群組與成員…", action: editGroup)
                    Button("加入 App 到此群組…") { model.addApplications(toGroup: group.id) }
                    Button("加入網站到此群組…", action: addWebsite)
                    Divider()
                    Button("重新命名…") { name = group.name; renaming = true }
                    Button("刪除群組", role: .destructive) { removing = true }
                } label: { Image(systemName: "ellipsis").frame(width: 20, height: 24) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.padding(18)

            Divider()

            if members.isEmpty {
                HStack(spacing: 12) {
                    Text("此群組暫時未有成員。").font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    if !model.document.rules.isEmpty {
                        Button("揀選現有項目…", action: editGroup)
                    }
                    Button("加入 App") { model.addApplications(toGroup: group.id) }
                    Button("加入網站", action: addWebsite)
                }.controlSize(.small).padding(.horizontal, 18).padding(.vertical, 14)
            } else {
                VStack(spacing: 0) {
                    ForEach(members) { rule in
                        HStack(spacing: 12) {
                            Group {
                                if let path = rule.match.apps.first {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 26, height: 26)
                                } else {
                                    Image(systemName: rule.match.processNames.isEmpty ? "globe" : "terminal")
                                        .font(.system(size: 16)).foregroundStyle(Palette.accent).frame(width: 26, height: 26)
                                }
                            }.frame(width: 30, height: 30)
                            Button { editRule(rule) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ruleTitle(rule)).font(.system(size: 12, weight: .medium)).foregroundStyle(.primary)
                                    Text(ruleSubtitle(rule)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Toggle("啟用", isOn: Binding(get: { rule.enabled }, set: { model.setRuleEnabled(rule.id, $0) }))
                                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                            Button("移出群組") { model.setRuleGroup(rule.id, groupID: nil) }
                                .buttonStyle(.borderless).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .opacity(rule.enabled ? 1 : 0.55)
                        if rule.id != members.last?.id { Divider().padding(.leading, 60) }
                    }
                }
                Divider()
                HStack(spacing: 10) {
                    Button(action: editGroup) { Label("管理成員", systemImage: "checklist") }
                    Button { model.addApplications(toGroup: group.id) } label: { Label("加入 App", systemImage: "plus") }
                    Button(action: addWebsite) { Label("加入網站", systemImage: "globe") }
                    Spacer()
                }.controlSize(.small).padding(.horizontal, 18).padding(.vertical, 11)
            }
        }
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.primary.opacity(0.055), lineWidth: 1))
        .disabled(model.editingLocked)
        .alert("重新命名群組", isPresented: $renaming) {
            TextField("群組名稱", text: $name)
            Button("取消", role: .cancel) { }
            Button("儲存") { model.renameGroup(group.id, name: name) }
        }
        .confirmationDialog("刪除群組「\(group.name)」？", isPresented: $removing) {
            Button("刪除群組", role: .destructive) { model.removeGroup(group.id) }
        } message: {
            Text("組內的 App 與網站不會被刪除，而會改為不屬於任何群組並可單獨選擇出口。")
        }
    }
}

private struct RuleRow: View {
    @ObservedObject var model: AppModel
    let rule: WhitelistRule
    let edit: () -> Void

    var body: some View {
        let title = ruleTitle(rule)
        let assignedGroup = model.document.group(for: rule)
        return HStack(spacing: 13) {
            Group {
                if let path = rule.match.apps.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 34, height: 34)
                } else {
                    Image(systemName: rule.match.processNames.isEmpty ? "globe" : "terminal").font(.system(size: 21)).foregroundStyle(Palette.accent)
                        .frame(width: 34, height: 34)
                }
            }.frame(width: 40, height: 42)
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                        if let assignedGroup {
                            Label(assignedGroup.name, systemImage: "square.stack.3d.up.fill")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Palette.accent)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Palette.accent.opacity(0.1), in: Capsule())
                        }
                    }
                    Text(ruleSubtitle(rule)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)

            if let assignedGroup {
                Menu {
                    Text("跟隨群組「\(assignedGroup.name)」：\(model.document.exitName(assignedGroup.via))")
                    Button("前往群組頁面…") { model.openSettings(.groups) }
                    Divider()
                    ForEach(model.document.groups.filter { $0.id != assignedGroup.id }) { other in
                        Button("改入「\(other.name)」（\(model.document.exitName(other.via))）") {
                            model.setRuleGroup(rule.id, groupID: other.id)
                        }
                    }
                    Button("移出群組（單獨選擇出口）") { model.setRuleGroup(rule.id, groupID: nil) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.accent)
                        Text(model.document.exitName(assignedGroup.via))
                            .font(.system(size: 12))
                            .lineLimit(1)
                    }
                }
                .frame(width: 165, alignment: .leading)
            } else {
                Picker("出口", selection: Binding(get: { rule.via }, set: { value in
                    var updated = rule; updated.via = value
                    Task { _ = await model.saveRule(updated) }
                })) {
                    ForEach(model.document.profiles) { exit in Text(exit.name).tag(exit.id) }
                    Text("直連").tag("direct")
                }.labelsHidden().frame(width: 165)
            }

            Toggle("啟用 \(title)", isOn: Binding(get: { rule.enabled }, set: { model.setRuleEnabled(rule.id, $0) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small).frame(width: 40)
            Menu {
                Button("編輯規則", action: edit)
                Button("複製規則") { model.duplicateRule(rule.id) }
                if !model.document.groups.isEmpty {
                    Divider()
                    Menu("所屬群組") {
                        Button(rule.groupID == nil ? "✓ 不加入群組（單獨選擇）" : "不加入群組（單獨選擇）") {
                            model.setRuleGroup(rule.id, groupID: nil)
                        }
                        Divider()
                        ForEach(model.document.groups) { group in
                            let prefix = rule.groupID == group.id ? "✓ " : ""
                            Button("\(prefix)\(group.name)（\(model.document.exitName(group.via))）") {
                                model.setRuleGroup(rule.id, groupID: group.id)
                            }
                        }
                    }
                }
                Divider()
                Button("向上移") { model.moveRule(rule.id, offset: -1) }.disabled(model.document.rules.first?.id == rule.id)
                Button("向下移") { model.moveRule(rule.id, offset: 1) }.disabled(model.document.rules.last?.id == rule.id)
                Divider()
                Button("移除規則", role: .destructive) { model.removeRule(rule.id) }
            } label: { Image(systemName: "ellipsis").frame(width: 17, height: 25) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }.padding(.horizontal, 16).padding(.vertical, 14).opacity(rule.enabled ? 1 : 0.55).disabled(model.editingLocked)
    }
}

private struct ExitCard: View {
    @ObservedObject var model: AppModel
    let exit: VPNExit
    @State private var renaming = false
    @State private var name = ""
    @State private var removing = false

    private var groupUsageCount: Int {
        model.document.groups.filter { $0.via == exit.id }.count
    }
    private var ruleUsageCount: Int {
        model.document.rules.filter { model.document.effectiveVia(for: $0) == exit.id }.count
    }
    private var isInUse: Bool {
        groupUsageCount > 0 || ruleUsageCount > 0 || model.document.defaultVia == exit.id || model.document.dnsVia == exit.id
    }

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "network").font(.system(size: 24, weight: .light)).foregroundStyle(Palette.accent)
                .frame(width: 52, height: 52).background(Palette.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Text(exit.name).font(.system(size: 15, weight: .semibold))
                    if model.document.preferredExitID == exit.id {
                        Text("預設").font(.system(size: 9, weight: .medium)).foregroundStyle(Palette.accent).padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Palette.accent.opacity(0.08), in: Capsule())
                    }
                    if isInUse && model.vpn.isActive {
                        Text("連線使用中").font(.system(size: 9, weight: .medium)).foregroundStyle(Palette.accent).padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Palette.accent.opacity(0.12), in: Capsule())
                    }
                }
                Text(exit.endpoint.isEmpty ? "WireGuard" : exit.endpoint).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
                Text("\(groupUsageCount) 個群組 · \(ruleUsageCount) 條規則使用此出口")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if model.document.preferredExitID != exit.id {
                Button("設為預設") { model.setPreferredExit(exit.id) }
            }
            Menu {
                Button("重新命名") { name = exit.name; renaming = true }
                Button("移除出口", role: .destructive) { removing = true }
            } label: { Image(systemName: "ellipsis").frame(width: 20, height: 24) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }.padding(20).background(Palette.card, in: RoundedRectangle(cornerRadius: 13)).disabled(model.editingLocked)
            .alert("重新命名出口", isPresented: $renaming) {
                TextField("名稱", text: $name)
                Button("取消", role: .cancel) { }
                Button("儲存") { model.renameProfile(exit.id, name: name) }
            }
            .confirmationDialog("移除 \(exit.name)？", isPresented: $removing) {
                Button(isInUse ? "移除並將相關項目改為直連" : "移除出口", role: .destructive) {
                    model.removeProfile(exit.id)
                }
            } message: {
                if isInUse {
                    Text("所有正在使用「\(exit.name)」的群組、應用程式／網站、預設出口及 DNS 設定都會自動切換至「直連」" + (model.vpn.serviceLoaded ? "，並即時更新目前連線。" : "。"))
                } else {
                    Text("此 WireGuard 出口設定將會從 RouteBar 移除。")
                }
            }
    }
}

private struct ConnectionSettings: View {
    @ObservedObject var model: AppModel
    @State private var via = "direct"
    @State private var server = ""
    @State private var strategy = "auto"
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            settingsCard("未匹配的流量", icon: "arrow.up.right") {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.document.defaultVia == "direct" ? "原本網絡 · 直連" : "使用 \(model.document.profiles.first { $0.id == model.document.defaultVia }?.name ?? model.document.defaultVia)")
                            .font(.system(size: 13, weight: .medium))
                        Text("白名單未命中時使用的出口。")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("未匹配的出口", selection: Binding(get: { model.document.defaultVia }, set: model.setDefaultVia)) {
                        Text("直連").tag("direct")
                        ForEach(model.document.profiles) { Text($0.name).tag($0.id) }
                    }.labelsHidden().frame(width: 170).disabled(model.editingLocked)
                }
            }
            settingsCard("DNS", icon: "globe") {
                VStack(alignment: .leading, spacing: 17) {
                    Text("所有 App 共用此 DNS 設定，獨立於白名單的流量出口。")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Picker("查詢出口", selection: $via) {
                        Text("原本網絡").tag("direct")
                        ForEach(model.document.profiles) { Text($0.name).tag($0.id) }
                    }
                    TextField("DNS 伺服器（留空使用預設）", text: $server).textFieldStyle(.roundedBorder)
                    Picker("地址策略", selection: $strategy) {
                        Text("自動").tag("auto")
                        Text("只用 IPv4").tag("ipv4_only")
                        Text("只用 IPv6").tag("ipv6_only")
                        Text("優先 IPv4").tag("prefer_ipv4")
                        Text("優先 IPv6").tag("prefer_ipv6")
                    }
                    HStack { Spacer(); Button("儲存 DNS 設定") { model.updateDNS(via: via, server: server, strategy: strategy) }
                        .disabled(model.editingLocked || (via == model.document.dnsVia && server == model.document.dnsServer && strategy == model.document.dnsStrategy)) }
                }
            }
            settingsCard("本次 App 授權", icon: "lock.shield") {
                Text("開啟 App 時向 macOS 要求一次管理員授權，不會自動啟動 VPN。授權後連線、斷線、套用規則及讀取日誌不再重複要求密碼。完全結束 App 會自動中斷 VPN 並結束本次授權；關閉視窗仍會保留選單列 App 與現有連線。")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            settingsCard("背景連線", icon: "power") {
                Text("關閉視窗後，RouteBar 會保留在選單列並維持分流連線；按「中斷連線」或完全結束 App 時，會自動停止分流服務並刪除生成的設定檔。停止或服務崩潰時，流量可能恢復直連。")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { via = model.document.dnsVia; server = model.document.dnsServer; strategy = model.document.dnsStrategy }
        .onChange(of: model.document.dnsVia) { via = $0 }
    }
}

private func settingsCard<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 20) {
        Label(title, systemImage: icon).font(.system(size: 14, weight: .semibold))
        content()
    }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(Palette.card, in: RoundedRectangle(cornerRadius: 13))
}

private struct ActivityView: View {
    @ObservedObject var controller: VPNController
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard("連線狀態", icon: "waveform.path") {
                VStack(alignment: .leading, spacing: 9) {
                    Text(controller.statusTitle).font(.system(size: 14, weight: .medium))
                    Text(controller.statusDetail).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
                    Text("服務運行不代表 VPN 出口已通過驗證。")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Button("重新整理狀態") { Task { await controller.refreshStatus() } }
                }
            }
            HStack {
                Text("最近日誌").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("讀取日誌…") { controller.refreshDiagnostics() }.disabled(controller.isPreparing || !controller.hasAuthorization)
            }
            Text(controller.diagnosticMessage).font(.system(size: 11)).foregroundStyle(.secondary)
            ScrollView([.vertical, .horizontal]) {
                Text(controller.logText.isEmpty ? "連線後可在這裡查看分流記錄。" : controller.logText)
                    .font(.system(size: 11, design: .monospaced)).textSelection(.enabled).padding(17).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(minHeight: 220).background(Palette.card, in: RoundedRectangle(cornerRadius: 11))
        }
    }
}

private struct GroupEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var group: RuleGroup
    @State private var selectedRuleIDs: Set<String> = []
    @State private var pendingAppPaths: [String] = []
    @State private var saving = false
    @State private var saveError: String?

    private var isExisting: Bool {
        model.document.groups.contains { $0.id == group.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(isExisting ? "編輯群組" : "新增群組").font(.system(size: 22, weight: .semibold))
                    Text("設定群組使用的連線出口，並選擇歸入此群組的 App 與網站。")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(.secondary) }.buttonStyle(.plain)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("群組名稱").font(.system(size: 12, weight: .semibold))
                        TextField("例如：工作、AI 工具、串流", text: $group.name).textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("群組連線出口").font(.system(size: 12, weight: .semibold))
                        Picker("使用出口", selection: $group.via) {
                            ForEach(model.document.profiles) { exit in Text(exit.name).tag(exit.id) }
                            Text("直連").tag("direct")
                        }.labelsHidden()
                        Text("此群組內所有項目都會自動使用上述出口。")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("群組成員").font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Button("選擇 App 加入…") { chooseApps() }
                        }

                        if !pendingAppPaths.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(pendingAppPaths, id: \.self) { path in
                                    HStack(spacing: 10) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 24, height: 24)
                                        Text(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent).font(.system(size: 12, weight: .medium))
                                        Text("新加入").font(.system(size: 9, weight: .medium)).foregroundStyle(Palette.accent)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Palette.accent.opacity(0.1), in: Capsule())
                                        Spacer()
                                        Button {
                                            pendingAppPaths.removeAll { $0 == path }
                                        } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                                    }.padding(8).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7))
                                }
                            }
                        }

                        if model.document.rules.isEmpty && pendingAppPaths.isEmpty {
                            Text("可先儲存空群組，或按「選擇 App 加入…」直接把應用程式加入此群組。")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                                .padding(.vertical, 8)
                        } else if !model.document.rules.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(model.document.rules) { rule in
                                    let checked = selectedRuleIDs.contains(rule.id)
                                    let currentGroup = model.document.group(for: rule)
                                    HStack(spacing: 10) {
                                        Toggle("", isOn: Binding(
                                            get: { checked },
                                            set: { isSelected in
                                                if isSelected { selectedRuleIDs.insert(rule.id) }
                                                else { selectedRuleIDs.remove(rule.id) }
                                            }
                                        )).labelsHidden()
                                        if let path = rule.match.apps.first {
                                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 22, height: 22)
                                        } else {
                                            Image(systemName: rule.match.processNames.isEmpty ? "globe" : "terminal")
                                                .font(.system(size: 14)).foregroundStyle(Palette.accent).frame(width: 22, height: 22)
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(ruleTitle(rule)).font(.system(size: 12, weight: .medium))
                                            Text(ruleSubtitle(rule)).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                        if let currentGroup, currentGroup.id != group.id {
                                            Text("目前在：\(currentGroup.name)")
                                                .font(.system(size: 10)).foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    if rule.id != model.document.rules.last?.id { Divider().padding(.leading, 40) }
                                }
                            }
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.primary.opacity(0.06), lineWidth: 1))
                        }
                    }
                }
            }

            Divider()
            HStack {
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("儲存群組") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(saving || model.editingLocked)
            }
        }
        .padding(28).frame(width: 540, height: 600).tint(Palette.accent).disabled(saving)
        .alert("無法儲存群組", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("知道了", role: .cancel) { saveError = nil }
        } message: { Text(saveError ?? "") }
        .onAppear {
            if !model.document.isKnownVia(group.via) {
                group.via = model.document.preferredExit?.id ?? "direct"
            }
            selectedRuleIDs = Set(model.document.rules.filter { $0.groupID == group.id }.map(\.id))
        }
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]; panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications"); panel.prompt = "加入"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let path = url.resolvingSymlinksInPath().path
            if let existing = model.document.rules.first(where: { $0.match.apps == [path] && !$0.match.hasDestinations && $0.match.processNames.isEmpty }) {
                selectedRuleIDs.insert(existing.id)
            } else if !pendingAppPaths.contains(path) {
                pendingAppPaths.append(path)
            }
        }
    }

    private func save() {
        saving = true
        Task {
            let success = await model.saveGroup(group, memberRuleIDs: selectedRuleIDs, newAppPaths: pendingAppPaths)
            saving = false
            if success {
                dismiss()
            } else {
                saveError = model.error
                model.error = nil
            }
        }
    }
}

private struct RuleEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var rule: WhitelistRule
    @State private var appPaths = ""
    @State private var processNames = ""
    @State private var suffixes = ""
    @State private var domains = ""
    @State private var cidrs = ""
    @State private var saving = false
    @State private var saveError: String?
    private func values(_ text: String) -> [String] { text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }

    var body: some View {
        let selectedGroup = model.document.group(for: rule)
        return VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.document.rules.contains { $0.id == rule.id } ? "編輯白名單" : "加入白名單").font(.system(size: 22, weight: .semibold))
                    Text("選擇 App、網站，以及所屬群組或單獨連線出口。")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(.secondary) }.buttonStyle(.plain)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    TextField("規則名稱", text: $rule.name).textFieldStyle(.roundedBorder)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("應用程式").font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Button("選擇 App…") { chooseApps() }
                        }
                        if appPaths.isEmpty { Text("所有 App；選擇 App 可限定網站規則的適用範圍。")
                            .font(.system(size: 11)).foregroundStyle(.secondary) }
                        else { ForEach(values(appPaths), id: \.self) { path in
                            HStack {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 24, height: 24)
                                Text(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent).font(.system(size: 12))
                                Spacer()
                                Button { appPaths = values(appPaths).filter { $0 != path }.joined(separator: "\n") } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                            }.padding(8).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7))
                        } }
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text("網站與子網域").font(.system(size: 12, weight: .semibold))
                        Text("每行一個，例如 chatgpt.com。留空則包含所選 App 的所有網站。")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        TextEditor(text: $suffixes).font(.system(size: 12, design: .monospaced)).frame(height: 68)
                            .padding(5).background(Palette.card).overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.2)))
                    }
                    DisclosureGroup("精確網站、程序與 IP 網段") {
                        VStack(alignment: .leading, spacing: 10) {
                            editorField("精確網站（不含子網域）", text: $domains)
                            editorField("程序名稱", text: $processNames)
                            editorField("目的 IP 網段（CIDR）", text: $cidrs)
                            editorField("App／Executable 路徑", text: $appPaths)
                        }.padding(.top, 10)
                    }.font(.system(size: 12))

                    VStack(alignment: .leading, spacing: 10) {
                        Picker("所屬群組", selection: Binding(
                            get: { rule.groupID ?? "" },
                            set: { rule.groupID = $0.isEmpty ? nil : $0 }
                        )) {
                            Text("不加入群組（單獨選擇出口）").tag("")
                            ForEach(model.document.groups) { group in
                                Text("\(group.name)（\(model.document.exitName(group.via))）").tag(group.id)
                            }
                        }
                        if let selectedGroup {
                            HStack(spacing: 8) {
                                Image(systemName: "square.stack.3d.up.fill").foregroundStyle(Palette.accent)
                                Text("此項目將跟隨群組「\(selectedGroup.name)」使用出口：\(model.document.exitName(selectedGroup.via))")
                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                        } else {
                            Picker("使用出口", selection: $rule.via) {
                                ForEach(model.document.profiles) { Text($0.name).tag($0.id) }
                                Text("直連（例外規則）").tag("direct")
                            }
                        }
                    }

                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "info.circle")
                        Text("同時選擇 App 與網站時，只有該 App 連接指定網站才會匹配。其他連線繼續按下一條規則處理。")
                    }.font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                Toggle("啟用規則", isOn: $rule.enabled).toggleStyle(.switch).controlSize(.small)
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("儲存規則") { save() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(saving || model.editingLocked)
            }
        }.padding(28).frame(width: 550, height: 680).tint(Palette.accent).disabled(saving)
            .alert("無法儲存規則", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("知道了", role: .cancel) { saveError = nil }
            } message: { Text(saveError ?? "") }
            .onAppear {
                if !model.document.isKnownVia(rule.via) {
                    rule.via = model.document.preferredExit?.id ?? "direct"
                }
                if let gid = rule.groupID, !model.document.groups.contains(where: { $0.id == gid }) {
                    rule.groupID = nil
                }
                appPaths = rule.match.apps.joined(separator: "\n")
                processNames = rule.match.processNames.joined(separator: "\n")
                suffixes = rule.match.domainSuffixes.joined(separator: "\n")
                domains = rule.match.domains.joined(separator: "\n")
                cidrs = rule.match.ipCIDRs.joined(separator: "\n")
            }
    }
    private func editorField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            TextEditor(text: text).font(.system(size: 11, design: .monospaced)).frame(height: 45).padding(4)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.2)))
        }
    }
    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]; panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications"); panel.prompt = "加入"
        if panel.runModal() == .OK {
            var paths = values(appPaths)
            for url in panel.urls { let path = url.resolvingSymlinksInPath().path; if !paths.contains(path) { paths.append(path) } }
            appPaths = paths.joined(separator: "\n")
        }
    }
    private func save() {
        rule.match.apps = values(appPaths); rule.match.processNames = values(processNames)
        rule.match.domainSuffixes = values(suffixes); rule.match.domains = values(domains); rule.match.ipCIDRs = values(cidrs)
        let isExisting = model.document.rules.contains { $0.id == rule.id }
        if !isExisting && rule.groupID != nil {
            rule.via = "direct"
        } else if !model.document.isKnownVia(rule.via) {
            rule.via = "direct"
        }
        if rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rule.name = values(appPaths).first.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? values(suffixes).first ?? values(domains).first ?? "自訂規則"
        }
        saving = true
        Task { let success = await model.saveRule(rule); saving = false; if success { dismiss() } else { saveError = model.error; model.error = nil } }
    }
}
