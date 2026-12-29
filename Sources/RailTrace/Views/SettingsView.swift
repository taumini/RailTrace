import SwiftUI
import AppKit

/// 设置窗口（⌘,）。
///
/// 目前只有统计口径与软件更新两组，独立窗口比塞进工具条更合适：
/// 用户可以一边看着统计页一边切，立刻看到数字变化。
struct SettingsView: View {

    @ObservedObject var model: AppModel
    @ObservedObject var updater: Updater

    private var updateButtonTitle: String {
        switch updater.phase {
        case .checking: return "正在检查…"
        case .downloading: return "正在下载…"
        case .downloaded: return "安装并重启"
        case .installing: return "正在安装…"
        case .available: return "下载更新"
        default: return "检查更新"
        }
    }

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

            Divider()

            Text("软件更新")
                .font(.system(size: 13, weight: .semibold))

            Toggle("自动更新", isOn: $model.autoUpdate)
                .toggleStyle(.switch)
                .controlSize(.small)
                .help("启动 RailTrace 时检查一次 GitHub Releases，发现新版本时弹窗提示「更新 / 忽略」；点击更新后下载，下载完成点「安装并重启」即可。关闭后仍可手动点击「检查更新」。")

            Text("开启后每次启动时检查一次是否有新版本，发现新版本会弹窗提示。关闭后仍可手动检查。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button(updateButtonTitle) { updater.primaryAction() }
                    .controlSize(.small)
                    .disabled(updater.isBusy)
                Button("项目主页") { NSWorkspace.shared.open(Updater.homepageURL) }
                    .controlSize(.small)
                if case .failed = updater.phase {
                    Button("手动更新") {
                        NSWorkspace.shared.open(updater.releasePageURL ?? Updater.fallbackReleasePageURL)
                    }
                    .controlSize(.small)
                }
                Spacer()
            }

            updateDetail

            Divider()

            HStack {
                Spacer()
                Text(AppVersion.display)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var updateDetail: some View {
        switch updater.phase {
        case .idle:
            EmptyView()
        case .checking:
            Text("正在检查 GitHub 上的最新版本…")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .upToDate:
            Text("已是最新版本（v\(Updater.currentVersion)）")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        case .available(let version):
            Text("发现新版本 v\(version)（当前 v\(Updater.currentVersion)）")
                .font(.system(size: 10.5))
                .foregroundStyle(.green)
        case .downloading(_, let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress)
                    .frame(width: 200)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        case .downloaded(let version):
            Text("v\(version) 已下载，点击「安装并重启」完成更新。")
                .font(.system(size: 10.5))
                .foregroundStyle(.green)
                .fixedSize(horizontal: false, vertical: true)
        case .installing(let version):
            Text("正在安装 v\(version)，完成后会自动重启…")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .failed(let detail):
            Text("更新失败：\(detail)")
                .font(.system(size: 10.5))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
