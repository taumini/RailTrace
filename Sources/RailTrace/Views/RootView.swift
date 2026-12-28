import SwiftUI

struct RootView: View {

    @ObservedObject var model: AppModel
    @StateObject private var mapCommands = MapCommand()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HSplitView {
                TripListView(model: model)
                    .frame(minWidth: 240, idealWidth: 280, maxWidth: 420)
                content
                    .frame(minWidth: 420)
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .sheet(item: $model.editor) { editor in
            TripEditorView(editor: editor)
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast)
                    .font(.system(size: 12))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.regularMaterial)
                            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                    )
                    .padding(.bottom, 20)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.toast)
    }

    // MARK: - 工具条

    private var toolbar: some View {
        HStack(spacing: 12) {
            Button {
                model.newTrip()
            } label: {
                Label("新增行程", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)

            Picker("年份", selection: $model.yearFilter) {
                Text("全部年份").tag(Int?.none)
                ForEach(model.years, id: \.self) { year in
                    Text("\(year)").tag(Int?.some(year))
                }
            }
            .frame(width: 130)

            Picker("类型", selection: $model.typeFilter) {
                Text("全部类型").tag(TrainType?.none)
                ForEach(TrainType.allCases, id: \.self) { type in
                    Text(type.label).tag(TrainType?.some(type))
                }
            }
            .frame(width: 120)

            Spacer()

            Button {
                model.fitAll()
            } label: {
                Label("适应全部", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .help("缩放到能看全部行程")

            Picker("", selection: $model.mainTab) {
                ForEach(AppModel.MainTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)

            Toggle("站名", isOn: $model.showStationLabels)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))

            Button {
                model.openSettings?()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
            }
            .buttonStyle(.borderless)
            .help("设置（⌘,）")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var content: some View {
        switch model.mainTab {
        case .map:
            MapCanvas(model: model, command: mapCommands)
                .overlay(alignment: .topLeading) {
                    // 左下角留给 MapKit 的「高德地图」版权标识，别盖住
                    legend
                }
                .overlay(alignment: .topTrailing) {
                    zoomControls
                }
                .overlay(alignment: .bottomTrailing) {
                    selectedTripCard
                }
        case .stats:
            StatsView(model: model)
        }
    }

    /// 选中行程的详情卡。列表行放不下车厢座位和时刻，这里补全。
    @ViewBuilder
    private var selectedTripCard: some View {
        if let trip = model.selectedTrip {
            let path = model.path(for: trip)
            let from = model.station(trip.fromTelecode)?.name ?? "?"
            let to = model.station(trip.toTelecode)?.name ?? "?"
            let depart = trip.departTime ?? path.scheduledDepart
            let arrive = trip.arriveTime ?? path.scheduledArrive

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(trip.trainCode)
                        .font(.system(size: 14, weight: .semibold))
                    Text(trip.type.label)
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule().fill(Color(nsColor: trip.type.color))
                        )
                        .foregroundStyle(.white)
                    Spacer()
                    Text(Dates.dayString(trip.date))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Button {
                        model.selectedTripID = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("取消选中")
                }

                VStack(alignment: .leading, spacing: 2) {
                    timeLine(time: depart, name: from, primary: true)
                    HStack(spacing: 6) {
                        // 竖线让两个站显得是「一趟」而不是两行文字
                        Rectangle()
                            .fill(.quaternary)
                            .frame(width: 1, height: 12)
                            .padding(.leading, 21)
                        if let duration = Times.duration(from: depart, to: arrive,
                                                         arriveDayOffset: path.arriveDayOffset) {
                            Text(duration)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    timeLine(time: arrive, name: to, primary: false)
                }

                HStack(spacing: 8) {
                    if let coachSeat = trip.coachSeatText {
                        Text(coachSeat)
                    }
                    if let model = trip.trainModel, !model.isEmpty { Text(model) }
                    if !trip.seatClass.isEmpty { Text(trip.seatClass) }
                    if let price = trip.ticketPrice { Text(String(format: "¥%g", price)) }
                    if path.distanceKm > 0 {
                        Text(String(format: "约 %.0f km", path.distanceKm))
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

                if !trip.note.isEmpty {
                    Text(trip.note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(width: 268, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.regularMaterial)
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
            )
            .padding(12)
        }
    }

    private func timeLine(time: String?, name: String, primary: Bool) -> some View {
        HStack(spacing: 6) {
            Text(time ?? "--:--")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(time == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                .frame(width: 44, alignment: .leading)
            Text(name)
                .font(.system(size: 12.5, weight: primary ? .medium : .regular))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private var zoomControls: some View {
        VStack(spacing: 0) {
            zoomButton("plus", help: "放大") { mapCommands.send(.zoomIn) }
            Rectangle()
                .fill(.quaternary)
                .frame(width: 20, height: 1)
            zoomButton("minus", help: "缩小") { mapCommands.send(.zoomOut) }
        }
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(.quaternary, lineWidth: 0.5)
        )
        .padding(12)
    }

    private func zoomButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(TrainType.allCases, id: \.self) { type in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color(nsColor: type.color))
                        .frame(width: 16, height: 3)
                    Text(type.label)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.regularMaterial)
        )
        .padding(12)
    }
}
