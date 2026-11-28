import Foundation
import Observation
import SwiftUI

/// 全局共享 UI 状态：账号弹窗、拉黑实时同步、未读数、全局 Toast 与登录后继续动作。
@MainActor @Observable
final class AppUIState {
    var isAccountSheetPresented = false
    var forceLoginSheet = false
    var blockedMIDs: Set<Int> = []
    var inboxUnread: InboxUnread?
    var acknowledgedConversationIDs: Set<Conversation.ID> = []
    /// 从播放器「前往节目」跳回展示对应番剧详情页的 seasonID。
    var presentedProgramSeasonID: Int? = nil
    /// 全局待导出的图片（用于长按「保存封面」等，通过系统文件导出，不申请相册权限）。
    var pendingImageExport: (data: Data, filename: String)? = nil
    var toastMessage: String?

    @ObservationIgnored private var pendingPostLoginAction: (() -> Void)?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    func presentAccountSheet() {
        forceLoginSheet = false
        isAccountSheetPresented = true
    }

    func presentAddAccountLoginSheet() {
        forceLoginSheet = true
        isAccountSheetPresented = true
    }

    func requireLogin(services: AppServices, then action: @escaping () -> Void) {
        if services.account.state.isAuthenticated {
            action()
        } else {
            pendingPostLoginAction = action
            forceLoginSheet = true
            isAccountSheetPresented = true
        }
    }

    func handleLoginSucceeded() {
        forceLoginSheet = false
        isAccountSheetPresented = false
        let action = pendingPostLoginAction
        pendingPostLoginAction = nil
        action?()
    }

    func handleAccountSheetDismissed() {
        forceLoginSheet = false
        pendingPostLoginAction = nil
    }

    func syncAccountSideEffects(using services: AppServices) async {
        guard services.account.state.isAuthenticated else {
            blockedMIDs = []
            inboxUnread = nil
            return
        }
        async let blockedTask = try? await services.blocking.blockedIDs()
        async let unreadTask = try? await services.inbox.unread()
        if let ids = await blockedTask {
            blockedMIDs = ids
        }
        inboxUnread = await unreadTask
    }

    func refreshUnread(using services: AppServices) async {
        guard services.account.state.isAuthenticated else {
            inboxUnread = nil
            return
        }
        if let summary = try? await services.inbox.unread() {
            inboxUnread = summary
        }
    }

    @discardableResult
    func blockUser(mid: Int, name: String? = nil, using services: AppServices) async -> Bool {
        guard mid > 0 else { return false }
        if !services.account.state.isAuthenticated {
            presentAddAccountLoginSheet()
            return false
        }
        do {
            try await services.blocking.setBlocked(true, mid: mid)
            blockedMIDs.insert(mid)
            let label = name.map { "已拉黑 \($0)" } ?? "已拉黑该用户"
            showToast(label)
            return true
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            presentAddAccountLoginSheet()
            return false
        } catch {
            showToast(Self.errorMessage(for: error, fallback: "拉黑失败，请稍后重试"))
            return false
        }
    }

    @discardableResult
    func unblockUser(mid: Int, using services: AppServices) async -> Bool {
        do {
            try await services.blocking.setBlocked(false, mid: mid)
            blockedMIDs.remove(mid)
            showToast("已解除拉黑")
            return true
        } catch {
            showToast(Self.errorMessage(for: error, fallback: "解除拉黑失败"))
            return false
        }
    }

    func addWatchLater(video: Video, using services: AppServices) async {
        await addWatchLater(videoKey: VideoKey(video), using: services)
    }

    func addWatchLater(videoKey: VideoKey, using services: AppServices) async {
        if !services.account.state.isAuthenticated {
            presentAddAccountLoginSheet()
            return
        }
        do {
            try await services.later.setIncluded(true, video: videoKey)
            showToast("已加入稍后再看")
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            presentAddAccountLoginSheet()
        } catch {
            showToast(Self.errorMessage(for: error, fallback: "添加稍后再看失败"))
        }
    }

    func saveCoverImage(urlString: String?, title: String) async {
        guard let url = BilibiliConstants.normalizedHTTPSURL(from: urlString) else {
            showToast("暂无可保存的封面")
            return
        }
        showToast("正在获取封面...")
        guard let data = await ImageDownloader.downloadData(from: url) else {
            showToast("获取封面失败")
            return
        }
        let safeTitle = title
            .replacingOccurrences(of: "/", with: "_")
            .prefix(24)
        pendingImageExport = (data, "iPili_\(safeTitle)_cover.jpg")
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.2)) {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }

    static func errorMessage(for error: Error, fallback: String) -> String {
        if let serviceError = error as? ServiceError {
            switch serviceError {
            case .loginRequired, .sessionExpired:
                return "请先登录 BiliBili 账户"
            case .rateLimited:
                return "操作过于频繁，请稍后再试"
            case .forbidden:
                return "暂无操作权限"
            case .insufficientStorage:
                return "设备可用存储空间不足"
            case .outcomeUnknown:
                return "网络超时，请刷新确认状态"
            case .rejected(_, let message) where !message.isEmpty:
                return message
            default:
                return fallback
            }
        }
        return fallback
    }
}
