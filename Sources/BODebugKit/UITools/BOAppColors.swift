//
//  BOAppColors.swift
//  MyApp2
//

import UIKit

/// 项目统一的语义化颜色配置。
///
/// 页面中优先使用这里的颜色，避免直接散落 `UIColor` 常量。
enum BOAppColors {

    // MARK: - Brand

    /// 主品牌色。
    static let primary = UIColor.orange

    /// 调试组件强调色，用于悬浮球环形进度和关键数值文本。
    static let debugAccent = BOAppColors.color(hex: 0x0A84FF)

    // MARK: - Background

    static let background = UIColor.systemBackground
    static let secondaryBackground = UIColor.secondarySystemBackground

    // MARK: - Text

    static let primaryText = UIColor.label
    static let secondaryText = UIColor.secondaryLabel

    // MARK: - Other

    static let separator = UIColor.separator
    static let success = UIColor.systemGreen
    static let warning = UIColor.systemOrange
    static let error = UIColor.systemRed

    // MARK: - Color Factory

    /// 生成随机颜色。
    /// - Parameter alpha: 透明度，超出 `0...1` 的值会被自动限制。
    static func random(alpha: CGFloat = 1.0) -> UIColor {
        UIColor(
            red: .random(in: 0...1),
            green: .random(in: 0...1),
            blue: .random(in: 0...1),
            alpha: min(max(alpha, 0), 1)
        )
    }

    /// 根据十六进制整数创建颜色，格式为 `0xRRGGBB`。
    static func color(hex: UInt32, alpha: CGFloat = 1.0) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: min(max(alpha, 0), 1)
        )
    }

    /// 根据十六进制字符串创建颜色。
    ///
    /// 支持 `#RGB`、`#RRGGBB`、`#RRGGBBAA`，也可以使用 `0x` 前缀。
    /// 字符串格式不正确时返回 `nil`。
    static func color(hex: String) -> UIColor? {
        var hexString = hex.trimmingCharacters(in: .whitespacesAndNewlines)

        if hexString.hasPrefix("#") {
            hexString.removeFirst()
        } else if hexString.lowercased().hasPrefix("0x") {
            hexString.removeFirst(2)
        }

        guard let value = UInt64(hexString, radix: 16) else {
            return nil
        }

        switch hexString.count {
        case 3:
            let red = CGFloat((value >> 8) & 0xF) / 15
            let green = CGFloat((value >> 4) & 0xF) / 15
            let blue = CGFloat(value & 0xF) / 15
            return UIColor(red: red, green: green, blue: blue, alpha: 1)

        case 6:
            return color(hex: UInt32(value))

        case 8:
            let red = CGFloat((value >> 24) & 0xFF) / 255
            let green = CGFloat((value >> 16) & 0xFF) / 255
            let blue = CGFloat((value >> 8) & 0xFF) / 255
            let alpha = CGFloat(value & 0xFF) / 255
            return UIColor(red: red, green: green, blue: blue, alpha: alpha)

        default:
            return nil
        }
    }
}