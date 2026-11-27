//
//  LoadableContent.swift
//  iPili
//

import SwiftUI

enum LoadState<Value> {
    case loading
    case loaded(Value)
    case failed
}

/// 统一的加载中 / 失败（可重试）呈现；成功内容由调用方提供。
struct LoadableContent<Value, Content: View>: View {
    let state: LoadState<Value>
    let retry: () -> Void
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        switch state {
        case .loading:
            ProgressView("加载中")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            ContentUnavailableView {
                Label("加载失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text("请检查网络后重试")
            } actions: {
                Button("重试", action: retry).buttonStyle(.borderedProminent)
            }
        case .loaded(let value):
            content(value)
        }
    }
}
