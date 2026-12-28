import SwiftUI

/// 设置窗口（⌘,）。
///
/// 目前只有统计口径一项，但独立窗口比塞进工具条更合适：
/// 用户可以一边看着统计页一边切，立刻看到数字变化。
struct SettingsView: View {

    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("统计")
                .font(.system(size: 13, weight: .semibold))

            Toggle("到过车站、常去车站包含途经站", isOn: $model.includePassThroughStations)
                .toggleStyle(.switch)
                .controlSize(.small)

            Text(model.includePassThroughStations
                 ? "当前：除了每趟的起点站和终点站，途中经停的车站也算作「到过」。"
                 : "当前：只统计每趟的起点站和终点站。中间经停的车站算「路过」，不算「到过」。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Text("里程、城市、车次类型等其他统计不受这个开关影响。里程一律按经停站直线距离累加估算。")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}
