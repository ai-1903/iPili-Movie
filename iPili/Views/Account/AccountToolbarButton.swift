import SwiftUI

/// 全局右上角「用户」按钮：
/// - 挂载于 Today、动态、番剧、资料库四个 Tab 顶部右侧
/// - 登录后更新为用户圆形头像，尺寸略小于按钮本体以保留完整的系统液态玻璃边框效果。
struct AccountToolbarButton: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    var body: some View {
        Button {
            uiState.presentAccountSheet()
        } label: {
            if let profile = services.account.state.profile {
                BilibiliImage(source: profile.avatarURL?.absoluteString) {
                    Image(systemName: "person.crop.circle.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.secondary)
                }
                .frame(width: 32, height: 32)
                .clipShape(Circle())
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 18, weight: .medium))
            }
        }
        .accessibilityLabel(services.account.state.isAuthenticated ? "个人账户" : "登录 BiliBili 账户")
        .accessibilityIdentifier("toolbar.account")
    }
}

/// 统一承载登录 / 已登录账户中心 Large Detent 的路由视图。
struct AccountSheetContainer: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    var body: some View {
        if !uiState.forceLoginSheet, let profile = services.account.state.profile {
            AccountSheetView(profile: profile)
        } else {
            LoginSheetView()
        }
    }
}
