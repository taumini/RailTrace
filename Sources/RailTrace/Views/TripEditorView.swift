import SwiftUI

struct TripEditorView: View {

    @ObservedObject var editor: TripEditorModel
    @FocusState private var focused: EditorField?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    dateRow
                    trainRow
                    stationSection
                    fetchRow
                    timeRow
                    detailRow
                    previewSection
                }
                .padding(16)
            }
            Divider()
            footer
        }
        .frame(width: 520, height: 504)
        .onChange(of: editor.focusRequest) { _, field in
            guard let field else { return }
            focused = field
        }
    }

    // MARK: - 头部

    private var header: some View {
        HStack {
            Text(editor.isNew ? "新增行程" : "编辑行程")
                .font(.system(size: 15, weight: .medium))
            Spacer()
            Button {
                editor.cancel()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - 表单

    private var dateRow: some View {
        HStack {
            Text("乘车日期")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            DatePicker("", selection: $editor.date, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
            Spacer()
        }
    }

    private var trainRow: some View {
        HStack {
            Text("车次")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            TextField("如 G531", text: $editor.trainCode)
                .textFieldStyle(.roundedBorder)
                .frame(width: 130)
                .focused($focused, equals: .train)
                .onChange(of: editor.trainCode) { _, _ in editor.refreshPreview() }
                .onSubmit { Task { await editor.fetchRoute() } }
            if editor.hasLocalRoute {
                Label("本地已有站序", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color(nsColor: .systemGreen))
            }
            Spacer()
        }
    }

    /// 查询按钮。放在车次 / 起点 / 终点**三个必填项之后**，
    /// 符合「填完再点」的操作顺序。查询结果也显示在按钮下方，
    /// 而不是甩到底部一条小字。
    private var fetchRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    Task { await editor.fetchRoute() }
                } label: {
                    HStack(spacing: 6) {
                        if editor.isFetching {
                            ProgressView().controlSize(.small)
                        }
                        Text(editor.isFetching ? "查询中…" : "查询线路")
                    }
                }
                .disabled(editor.isFetching)
                .help(editor.hasLocalRoute
                      ? "本地已有这趟车的站序，直接使用"
                      : "向 12306 查询这趟车的经停站")

                if let issue = editor.missingRequirement, !editor.hasLocalRoute {
                    Text(issue)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            if let message = editor.statusMessage {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: editor.statusIsError
                          ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(editor.statusIsError
                                         ? Color(nsColor: .systemRed)
                                         : Color(nsColor: .systemGreen))
                        .padding(.top, 1)
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(editor.statusIsError
                                         ? Color(nsColor: .systemRed).opacity(0.9)
                                         : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.leading, 62)
    }

    private var stationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            stationPicker(
                title: "起点",
                query: $editor.fromQuery,
                field: .from,
                station: editor.fromStation,
                unmatched: editor.fromUnmatched,
                suggestions: editor.fromSuggestions,
                onTextChange: { editor.fromQueryChanged() },
                onSubmit: { editor.commitFromQuery() },
                onPick: { editor.pickFrom($0) }
            )
            stationPicker(
                title: "终点",
                query: $editor.toQuery,
                field: .to,
                station: editor.toStation,
                unmatched: editor.toUnmatched,
                suggestions: editor.toSuggestions,
                onTextChange: { editor.toQueryChanged() },
                onSubmit: { editor.commitToQuery() },
                onPick: { editor.pickTo($0) }
            )
        }
    }

    private func stationPicker(
        title: String,
        query: Binding<String>,
        field: EditorField,
        station: Station?,
        unmatched: Bool,
        suggestions: [Station],
        onTextChange: @escaping () -> Void,
        onSubmit: @escaping () -> Void,
        onPick: @escaping (Station) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 62, alignment: .leading)
                TextField("站名 / 拼音 / 首字母", text: query)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                    .focused($focused, equals: field)
                    .onChange(of: query.wrappedValue) { _, _ in onTextChange() }
                    .onSubmit { onSubmit() }
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color(nsColor: .systemRed).opacity(unmatched ? 0.6 : 0),
                                          lineWidth: 1)
                    )
                if let station {
                    Text(station.city)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else if unmatched {
                    // 之前这里是静默的：框里看着填好了，内部却是 nil
                    Text(suggestions.isEmpty ? "查不到这个站" : "请从候选中选择")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(nsColor: .systemRed).opacity(0.9))
                }
                Spacer()
            }
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(suggestions) { s in
                        Button {
                            onPick(s)
                        } label: {
                            HStack(spacing: 6) {
                                Text(s.name)
                                    .font(.system(size: 12))
                                Text(s.city)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().opacity(0.4)
                    }
                }
                .padding(.leading, 62)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.background.secondary)
                )
            }
        }
    }

    private var detailRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                label("席别")
                Picker("席别", selection: $editor.seatClass) {
                    ForEach(SeatClass.all, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 100)

                label("车厢")
                TextField("03", text: $editor.coachNo)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 50)

                label("座位")
                TextField("12A", text: $editor.seatNo)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 58)

                // 座位位置：卧铺/无座没有这一说，所以留一个「不填」
                label("位置")
                Picker("位置", selection: $editor.seatPosition) {
                    Text("不填").tag("")
                    ForEach(SeatPosition.all, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 74)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))

            HStack(spacing: 10) {
                label("车型")
                TextField("如 CR400AF", text: $editor.trainModel)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                // 常见车型点一下填进去，省得每次手打，也让统计口径统一
                Menu {
                    ForEach(TrainModel.common, id: \.self) { model in
                        Button(model) { editor.trainModel = model }
                    }
                    Divider()
                    Button("清空") { editor.trainModel = "" }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 16)
                .help("常见车型")

                label("票价")
                HStack(spacing: 3) {
                    Text("¥").foregroundStyle(.secondary)
                    TextField("553", text: $editor.ticketPriceText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 62)
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))

            HStack(spacing: 10) {
                label("备注")
                TextField("如 取票窗口 / 同行", text: $editor.note)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
    }

    /// 时刻行：站序自带时刻会自动填进来，用户也可以照票根改。
    private var timeRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                label("发车")
                timeField("08:00", text: $editor.departText, invalid: editor.departInvalid)
                Text("→")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                label("到站")
                timeField("12:28", text: $editor.arriveText, invalid: editor.arriveInvalid)
                if let duration = editor.durationText {
                    Text(duration)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text(hint)
                .font(.system(size: 10.5))
                .foregroundStyle(editor.departInvalid || editor.arriveInvalid
                                 ? Color(nsColor: .systemRed).opacity(0.9)
                                 : Color.secondary.opacity(0.7))
                .padding(.leading, 62)
        }
    }

    private var hint: String {
        if editor.departInvalid || editor.arriveInvalid {
            return "时刻按 08:35 或 835 填写"
        }
        if editor.previewPath?.scheduledDepart != nil || editor.previewPath?.scheduledArrive != nil {
            return "已按站序自动填入，可照票根修改"
        }
        return "填了车次和起终点后，站序里的时刻会自动填进来"
    }

    private func timeField(_ placeholder: String, text: Binding<String>, invalid: Bool) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.roundedBorder)
            .frame(width: 64)
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color(nsColor: .systemRed).opacity(invalid ? 0.6 : 0), lineWidth: 1)
            )
    }

    // MARK: - 预览

    @ViewBuilder
    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("线路预览")
                .font(.system(size: 12, weight: .medium))
            if let path = editor.previewPath, !path.isEmpty {
                HStack(spacing: 8) {
                    Text(String(format: "约 %.0f km", path.distanceKm))
                        .font(.system(size: 12, weight: .medium))
                    Text(path.distanceNote)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                if path.stopNames.count > 1 {
                    Text(path.stopNames.joined(separator: " › "))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if editor.hasLocalRoute {
                Text("本地已有 \(editor.trainCode.uppercased()) 的站序，选好起终点即可预览")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else if !editor.trainCode.isEmpty {
                Text("本地没有这趟车的站序，查询线路会向 12306 请求")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            } else {
                Text("选好起终点后显示线路")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.background.secondary)
        )
    }

    // MARK: - 底部

    private var footer: some View {
        HStack {
            Spacer()
            Button("取消") { editor.cancel() }
                .keyboardShortcut(.cancelAction)
            Button("保存") { editor.save() }
                .keyboardShortcut(.defaultAction)
                .disabled(!editor.canSave)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
