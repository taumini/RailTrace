import SwiftUI

struct StatsView: View {

    @ObservedObject var model: AppModel

    var body: some View {
        let stats = model.stats
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headline(stats)
                distanceBuckets(stats)
                typeBreakdown(stats)
                models(stats)
                cities(stats)
                stations(stats)
                extremes(stats)
            }
            .padding(20)
        }
    }

    // MARK: - 概览

    private func headline(_ stats: RailStats) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                statCard("行程", "\(stats.tripCount)", "趟", Color(nsColor: .systemBlue))
                statCard("总里程", String(format: "%.0f", stats.totalKm), "km", Color(nsColor: .systemGreen))
                statCard("覆盖城市", "\(stats.cityCount)", "座", Color(nsColor: .systemOrange))
                statCard("到过车站", "\(stats.stationCount)", "个", Color(nsColor: .systemPurple))
            }
            Text("里程按经停站直线距离累加估算，比票面里程低约 5~10%，只作参考。")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Text(stats.includesPassThrough
                 ? "「到过车站」包含途经站，可在「设置」里改为只算起终点。"
                 : "「到过车站」只算每趟的起点与终点，可在「设置」里改为包含途经站。")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }

    private func statCard(_ title: String, _ value: String, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(color)
                Text(unit)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.background.secondary)
        )
    }

    // MARK: - 里程区间

    private func distanceBuckets(_ stats: RailStats) -> some View {
        group("里程区间分布") {
            let maxCount = stats.distanceBuckets.map(\.count).max() ?? 1
            VStack(spacing: 6) {
                ForEach(Array(stats.distanceBuckets.enumerated()), id: \.offset) { _, bucket in
                    HStack(spacing: 10) {
                        Text(bucket.label)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(width: 78, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(.quaternary)
                                    .frame(height: 12)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color.accentColor.opacity(0.75))
                                    .frame(width: geo.size.width * CGFloat(bucket.count) / CGFloat(maxCount), height: 12)
                            }
                            .frame(height: 12)
                        }
                        .frame(height: 12)
                        Text("\(bucket.count)")
                            .font(.system(size: 11))
                            .frame(width: 24, alignment: .trailing)
                    }
                }
            }
        }
    }

    // MARK: - 车次类型

    private func typeBreakdown(_ stats: RailStats) -> some View {
        group("车次类型") {
            VStack(spacing: 8) {
                ForEach(stats.groupCounts, id: \.group) { item in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(Color(nsColor: colorFor(item.group)))
                            .frame(width: 8, height: 8)
                        Text(item.group.label)
                            .font(.system(size: 12))
                            .frame(width: 48, alignment: .leading)
                        Text("\(item.count) 趟")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                if !stats.typeCounts.isEmpty {
                    Divider().opacity(0.4)
                    HStack(spacing: 6) {
                        ForEach(stats.typeCounts, id: \.type) { item in
                            Text("\(item.type.rawValue) \(item.count)")
                                .font(.system(size: 10))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color(nsColor: item.type.color).opacity(0.14))
                                )
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    private func colorFor(_ group: TrainGroup) -> NSColor {
        switch group {
        case .highSpeed: return TrainType.g.color
        case .emu: return TrainType.d.color
        case .suburban: return TrainType.s.color
        case .conventional: return TrainType.other.color
        }
    }

    // MARK: - 车型

    private func models(_ stats: RailStats) -> some View {
        group("坐过的车型") {
            if stats.modelCounts.isEmpty {
                Text("在行程里填了车型就会统计")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            } else {
                FlowChips(items: stats.modelCounts.map { "\($0.model) · \($0.count)" })
            }
        }
    }

    // MARK: - 城市

    private func cities(_ stats: RailStats) -> some View {
        group("常去城市 Top 10") {
            if stats.cities.isEmpty {
                Text("暂无数据").font(.system(size: 11)).foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 5) {
                    ForEach(Array(stats.cities.prefix(10).enumerated()), id: \.offset) { index, item in
                        HStack(spacing: 8) {
                            Text("\(index + 1)")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .frame(width: 16, alignment: .trailing)
                            Text(item.name)
                                .font(.system(size: 12))
                            Spacer()
                            Text("\(item.count) 次")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 车站

    private func stations(_ stats: RailStats) -> some View {
        group("常去车站 Top 15", note: stats.includesPassThrough ? "含经停站" : "仅起终点") {
            if stats.topStations.isEmpty {
                Text("暂无数据").font(.system(size: 11)).foregroundStyle(.tertiary)
            } else {
                FlowChips(items: stats.topStations.map { "\($0.name) · \($0.count)" })
            }
        }
    }

    // MARK: - 里程 / 时长之最

    /// 最长、最短各一个区块，每个区块两行：里程一行、时间一行。
    private func extremes(_ stats: RailStats) -> some View {
        group("里程与时长之最") {
            VStack(alignment: .leading, spacing: 12) {
                extremeBlock(
                    title: "最长一趟",
                    icon: "arrow.up.right",
                    color: Color(nsColor: .systemOrange),
                    kmTrip: stats.longestTrip,
                    kmValue: stats.longestTrip == nil
                        ? "—" : String(format: "约 %.0f km", stats.longestKm),
                    durationTrip: stats.longestDurationTrip,
                    minutes: stats.longestDurationMinutes
                )
                Divider().opacity(0.35)
                extremeBlock(
                    title: "最短一趟",
                    icon: "arrow.down.right",
                    color: Color(nsColor: .systemTeal),
                    kmTrip: stats.shortestTrip,
                    kmValue: stats.shortestTrip == nil
                        ? "—" : String(format: "约 %.0f km", stats.shortestKm),
                    durationTrip: stats.shortestDurationTrip,
                    minutes: stats.shortestDurationMinutes
                )
            }
        }
    }

    private func extremeBlock(title: String,
                              icon: String,
                              color: Color,
                              kmTrip: Trip?,
                              kmValue: String,
                              durationTrip: Trip?,
                              minutes: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(color)
            }
            extremeRow(kind: "里程", trip: kmTrip, value: kmValue, color: color)
            extremeRow(kind: "时间", trip: durationTrip,
                       value: durationTrip == nil ? "—" : StatsView.durationText(minutes),
                       color: color)
        }
    }

    private func extremeRow(kind: String, trip: Trip?, value: String, color: Color) -> some View {
        HStack(spacing: 8) {
            if let trip {
                let from = model.station(trip.fromTelecode)?.name ?? "?"
                let to = model.station(trip.toTelecode)?.name ?? "?"
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(trip.trainCode)  \(from) → \(to)")
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    Text(Dates.dayString(trip.date))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("暂无数据")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 8)
            // 「里程」「时间」标在行程后面，两个区块各两行时才分得清
            Text(kind)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.quaternary)
                )
            Text(value)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(trip == nil ? Color.secondary : color)
                .lineLimit(1)
        }
    }

    private static func durationText(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h == 0 { return "\(m) 分" }
        if m == 0 { return "\(h) 小时" }
        return "\(h) 小时 \(m) 分"
    }

    // MARK: - 容器

    private func group<Content: View>(_ title: String,
                                      note: String? = nil,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                if let note {
                    Text(note)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule().fill(.quaternary)
                        )
                }
                Spacer(minLength: 0)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.background.secondary)
        )
    }
}

/// 一行自动折行的胶囊标签。
struct FlowChips: View {
    var items: [String]

    var body: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.system(size: 11))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(.quaternary)
                    )
            }
        }
    }
}

/// 简单的流式布局：一行放不下就换行。
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
