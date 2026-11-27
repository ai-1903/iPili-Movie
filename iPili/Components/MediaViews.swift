//
//  MediaViews.swift
//  iPili
//
//  封面、头像与时长角标。图片资源通过参数传入；缺失时回退。
//

import SwiftUI

/// 16:9 封面。`assetName` 为 nil 时显示回退占位。
struct CoverView: View {
    let assetName: String?
    var duration: TimeInterval? = nil

    var body: some View {
        Color(.secondarySystemFill)
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let assetName {
                    Image(assetName).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .overlay(alignment: .bottomTrailing) {
                if let duration {
                    // 能力缺口：系统没有“媒体时长角标”组件，此处最小化自定义。
                    Text(Format.duration(duration))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.6), in: .capsule)
                        .padding(6)
                }
            }
            .accessibilityHidden(true)
    }
}

/// 圆形头像；assetName 为 nil 时回退到系统图标。
struct AvatarView: View {
    let assetName: String?
    var size: CGFloat = 32

    var body: some View {
        Group {
            if let assetName {
                Image(assetName).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable().scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// 播放量 / 弹幕量统计行（图标约束：play.circle、quote.bubble）。
struct VideoStatsView: View {
    let playCount: Int
    let danmakuCount: Int

    @ViewBuilder private var items: some View {
        Label(Format.count(playCount), systemImage: "play.circle").fixedSize()
        Label(Format.count(danmakuCount), systemImage: "quote.bubble").fixedSize()
    }

    var body: some View {
        // 大号字体下横排放不下时自动改为竖排，避免数字被逐字折行。
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { items }
            VStack(alignment: .leading, spacing: 4) { items }
        }
        .labelStyle(.titleAndIcon)
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Format.count(playCount)) 次播放，\(Format.count(danmakuCount)) 条弹幕")
    }
}
