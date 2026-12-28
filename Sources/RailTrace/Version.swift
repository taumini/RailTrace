import Foundation

/// 版本号唯一真相源。
/// 改版本只改这里，build.sh 会把它写进 Info.plist，界面也读它。
/// 规则：小修复改第三位（0.1.1），较大更新改第二位（0.2），大改改第一位（1.0）。
enum AppVersion {
    static let current = "1.2.1"
    static let build = "1"

    static var display: String { "v\(current)" }
}
