import AppKit
import SwiftUI

@main
struct RouteBarApp: App {
    @NSApplicationDelegateAdaptor(RouteBarAppDelegate.self) private var delegate
    var body: some Scene {
        MenuBarExtra {
            RouteBarMenu(model: delegate.model)
        } label: {
            Image(systemName: delegate.model.vpn.status == .connected ? "shield.lefthalf.filled" : "shield")
                .accessibilityLabel("RouteBar")
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class RouteBarAppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var endingSession = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let index = CommandLine.arguments.firstIndex(of: "--config"), CommandLine.arguments.indices.contains(index + 1) {
            let url = URL(fileURLWithPath: CommandLine.arguments[index + 1])
            Task { await model.loadConfiguration(at: url); model.openSettings() }
        } else { model.openSettings() }
        Task { await model.vpn.authorizeSession() }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !endingSession else { return .terminateLater }
        endingSession = true
        Task {
            let shouldTerminate = await terminateWithVPNDisconnect()
            if shouldTerminate {
                await SessionAuthorization.shared.endSession()
            } else {
                model.vpn.resumeAfterCancelledTermination()
                endingSession = false
            }
            sender.reply(toApplicationShouldTerminate: shouldTerminate)
        }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func terminateWithVPNDisconnect() async -> Bool {
        switch await model.vpn.prepareForTermination() {
        case .readyToTerminate:
            return true
        case .requiresAuthorization:
            return await promptUnauthorizedTermination(detail: nil)
        case .failed(let message):
            if !model.vpn.hasAuthorization && model.vpn.backendAvailable {
                return await promptUnauthorizedTermination(detail: message)
            }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "未能自動中斷 VPN 連線"
            alert.informativeText = "\(message)\n\n如果直接結束，背景分流服務可能會繼續運行。"
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "直接結束")
            NSApp.activate(ignoringOtherApps: true)
            return alert.runModal() == .alertSecondButtonReturn
        }
    }

    private func promptUnauthorizedTermination(detail: String?) async -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "退出前需要授權以中斷 VPN"
        let reason = detail.map { "\($0)\n\n" } ?? ""
        alert.informativeText = "\(reason)背景分流服務仍在運行，但目前未有有效管理員授權，無法自動停止服務。"
        if model.vpn.backendAvailable {
            alert.addButton(withTitle: "授權並中斷連線")
            alert.addButton(withTitle: "直接結束（保留連線）")
            alert.addButton(withTitle: "取消")
            NSApp.activate(ignoringOtherApps: true)
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                do {
                    try await model.vpn.authorization.authorize()
                    return await terminateWithVPNDisconnect()
                } catch {
                    return false
                }
            case .alertSecondButtonReturn:
                return true
            default:
                return false
            }
        } else {
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "直接結束")
            NSApp.activate(ignoringOtherApps: true)
            return alert.runModal() == .alertSecondButtonReturn
        }
    }
}

struct RouteBarMenu: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Text(model.vpn.statusTitle)
        Text("\(model.document.rules.filter(\.enabled).count) 條白名單規則已啟用")
        Divider()
        if !model.vpn.hasAuthorization {
            Button(model.vpn.isAuthorizing ? "等待管理員授權…" : "授權本次開啟…") { model.vpn.requestAuthorization() }
                .disabled(model.vpn.isAuthorizing || model.vpn.isTerminating || !model.vpn.backendAvailable)
        }
        if model.vpn.isActive {
            if model.hasUnappliedChanges {
                Button("套用白名單變更") { model.applyChanges() }.disabled(model.editingLocked || !model.vpn.hasAuthorization)
            }
            Button("中斷連線") { model.vpn.disconnect() }.disabled(model.vpn.isPreparing || model.vpn.isTerminating || !model.vpn.hasAuthorization)
        } else {
            Button("連線") { model.connect() }.disabled(!model.canConnect)
        }
        Divider()
        Button("開啟白名單…") { model.openSettings(.whitelist) }.keyboardShortcut(",")
        Button("群組…") { model.openSettings(.groups) }
        Button("VPN 出口…") { model.openSettings(.exits) }
        Button("活動記錄…") { model.openSettings(.activity) }
        Divider()
        Button("結束 RouteBar") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

@MainActor
final class SettingsWindowPresenter: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowPresenter()
    private var window: NSWindow?
    func show(model: AppModel) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: RouteBarSettings(model: model)))
        window.title = "RouteBar"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 1000, height: 720))
        window.minSize = NSSize(width: 920, height: 660)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func windowWillClose(_ notification: Notification) { window = nil }
}
