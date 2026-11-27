//
//  Formatting.swift
//  iPili
//

import Foundation

enum Format {
    /// 12:05 / 1:23:45
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// 1.2万 等本地化紧凑计数
    static func count(_ value: Int) -> String {
        value.formatted(.number.notation(.compactName))
    }
}
