import SwiftUI

struct TripListView: View {

    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.filteredTrips.isEmpty {
                emptyState
            } else {
                List(selection: $model.selectedTripID) {
                    ForEach(model.filteredTrips) { trip in
                        TripRow(trip: trip, model: model)
                            .tag(trip.id)
                            .contextMenu {
                                Button("编辑") { model.edit(trip) }
                                Button("删除", role: .destructive) { model.delete(trip.id) }
                            }
                    }
                }
                .listStyle(.inset)
                // 双击行进编辑：用事件级监听，绝不往行上挂手势。
                // 行上任何一种 TapGesture 都会让单击先等双击判定，
                // List 的原生选中就被吞掉了（1.1.1 的 bug 就是这么来的）。
                // 双击时第一击已经让 List 选中该行，第二击这里再打开编辑器。
                .background(
                    ListDoubleClickProbe {
                        // 已经在编辑中就别再换一条，避免把用户填了一半的内容顶掉
                        guard model.editor == nil,
                              let id = model.selectedTripID,
                              let trip = model.trips.first(where: { $0.id == id })
                        else { return }
                        model.edit(trip)
                    }
                )
            }
        }
        .background(.background.secondary)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "map")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.tertiary)
            Text("还没有行程")
                .font(.system(size: 13, weight: .medium))
            Text("点「新增行程」记下第一趟火车")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct TripRow: View {

    let trip: Trip
    @ObservedObject var model: AppModel

    var body: some View {
        let path = model.path(for: trip)
        let from = model.station(trip.fromTelecode)?.name ?? "?"
        let to = model.station(trip.toTelecode)?.name ?? "?"
        let isSelected = model.selectedTripID == trip.id
        let depart = trip.departTime ?? path.scheduledDepart
        let arrive = trip.arriveTime ?? path.scheduledArrive

        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(trip.trainCode)
                    .font(.system(size: 13, weight: .medium))
                if isSelected {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("已选")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Text(Dates.dayString(trip.date))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            // 有时刻时按「08:00 北京南 → 12:28 上海虹桥」排，一眼看出车次时间
            HStack(spacing: 4) {
                if let depart {
                    Text(depart)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Text(from)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Image(systemName: "arrow.right")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                if let arrive {
                    Text(arrive)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Text(to)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Label {
                    Text(path.distanceKm > 0 ? String(format: "约 %.0f km", path.distanceKm) : "里程未知")
                } icon: {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.system(size: 9))
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

                if !trip.seatClass.isEmpty {
                    Text(trip.seatClass)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                if let model = trip.trainModel, !model.isEmpty {
                    Text(model)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                if let coachSeat = trip.coachSeatText {
                    Text(coachSeat)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                if let price = trip.ticketPrice {
                    Text(String(format: "¥%g", price))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - 双击探针

/// 只为「双击列表行 → 打开编辑器」而存在的透明探针。
///
/// 不用 SwiftUI 手势的原因：任何 `.onTapGesture` / `.simultaneousGesture`
/// 挂在行上都会让单击先等双击判定超时，List 自带的选中就再也不触发了。
/// 这里改在窗口事件层看 `clickCount`，返回事件本身，单击一点都不受影响。
///
/// 位置判断靠这个视图自己的 bounds——它作为 List 的背景，尺寸与列表一致。
private struct ListDoubleClickProbe: NSViewRepresentable {

    var onDoubleClick: () -> Void

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ view: ProbeView, context: Context) {
        view.onDoubleClick = onDoubleClick
    }

    final class ProbeView: NSView {

        var onDoubleClick: (() -> Void)?
        private var monitor: Any?

        /// 只做位置与事件监听，绝不参与命中测试。
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.handle(event)
                return event
            }
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }

        private func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func handle(_ event: NSEvent) {
            guard event.clickCount == 2,
                  let window,
                  event.window === window
            else { return }
            let point = convert(event.locationInWindow, from: nil)
            guard bounds.contains(point) else { return }
            onDoubleClick?()
        }
    }
}
