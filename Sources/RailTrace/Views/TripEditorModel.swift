import Foundation

/// 编辑器里的可聚焦字段。
enum EditorField: Hashable {
    case train
    case from
    case to
}

/// 新增 / 编辑行程。
///
/// 站序靠 12306 直连接口现场查：查不到也能存，只是画不出完整折线。
@MainActor
final class TripEditorModel: ObservableObject, Identifiable {

    private let model: AppModel
    /// 新建还是编辑。标题和空态文案要用。
    let isNew: Bool

    let id: UUID

    @Published var date: Date
    @Published var trainCode: String
    @Published var fromQuery: String = ""
    @Published var toQuery: String = ""
    @Published var fromStation: Station?
    @Published var toStation: Station?
    @Published var seatClass: String
    @Published var coachNo: String = ""
    @Published var seatNo: String = ""
    /// 空字符串表示「不填」。
    @Published var seatPosition: String = ""
    @Published var trainModel: String = ""
    @Published var departText: String = ""
    @Published var arriveText: String = ""
    @Published var ticketPriceText: String = ""
    @Published var note: String = ""

    @Published var isFetching = false
    @Published var statusMessage: String?
    @Published var statusIsError = false
    @Published var previewPath: ResolvedPath?

    /// 想让哪个输入框拿到焦点。视图监听它并转成 FocusState。
    @Published var focusRequest: EditorField?

    init(trip: Trip?, model: AppModel) {
        self.model = model
        self.isNew = trip == nil
        let base = trip ?? Trip(date: Dates.startOfDay(Date()), trainCode: "",
                                 fromTelecode: "", toTelecode: "", seatClass: "二等座",
                                 ticketPrice: nil, note: "")
        self.id = base.id
        self.date = base.date
        self.trainCode = base.trainCode
        self.seatClass = base.seatClass
        self.note = base.note
        self.coachNo = base.coachNo ?? ""
        self.seatNo = base.seatNo ?? ""
        self.seatPosition = base.seatPosition ?? ""
        self.trainModel = base.trainModel ?? ""
        self.departText = base.departTime ?? ""
        self.arriveText = base.arriveTime ?? ""
        self.ticketPriceText = base.ticketPrice.map { String(format: "%g", $0) } ?? ""

        if let trip {
            let from = RailData.shared.station(trip.fromTelecode)
            let to = RailData.shared.station(trip.toTelecode)
            self.fromStation = from
            self.toStation = to
            self.fromQuery = from?.name ?? ""
            self.toQuery = to?.name ?? ""
        }
        refreshPreview()
    }

    static func newTrip(model: AppModel) -> TripEditorModel {
        TripEditorModel(trip: nil, model: model)
    }

    static func edit(_ trip: Trip, model: AppModel) -> TripEditorModel {
        TripEditorModel(trip: trip, model: model)
    }

    // MARK: - 候选

    var fromSuggestions: [Station] {
        guard !fromQuery.isEmpty else { return [] }
        return RailData.shared.search(fromQuery)
            .filter { $0.telecode != toStation?.telecode }
            .filter { $0.telecode != fromStation?.telecode }
            .prefix(8)
            .map { $0 }
    }

    var toSuggestions: [Station] {
        guard !toQuery.isEmpty else { return [] }
        return RailData.shared.search(toQuery)
            .filter { $0.telecode != fromStation?.telecode }
            .filter { $0.telecode != toStation?.telecode }
            .prefix(8)
            .map { $0 }
    }

    func pickFrom(_ station: Station) {
        fromStation = station
        fromQuery = station.name
        refreshPreview()
    }

    func pickTo(_ station: Station) {
        toStation = station
        toQuery = station.name
        refreshPreview()
    }

    /// 起终点文本变了。**输入的站名与某个站完全一致时直接选中**，
    /// 否则用户手打完站名却没点候选，起终点仍是 nil。
    func fromQueryChanged() {
        if let exact = RailData.shared.exactStation(fromQuery) {
            fromStation = exact
        } else if let current = fromStation,
                  Station.normalize(current.name) == Station.normalize(fromQuery) {
            // 同名站有多个时保留已选的那个，别把用户选好的清掉
        } else {
            fromStation = nil
        }
        refreshPreview()
    }

    func toQueryChanged() {
        if let exact = RailData.shared.exactStation(toQuery) {
            toStation = exact
        } else if let current = toStation,
                  Station.normalize(current.name) == Station.normalize(toQuery) {
            // 同名站有多个时保留已选的那个
        } else {
            toStation = nil
        }
        refreshPreview()
    }

    // MARK: - 站名校验（给界面做即时反馈）

    /// 起点输入框里打了字，但没匹配到任何车站。
    /// 之前这种情况完全静默：框里看着填好了，内部却是 nil，
    /// 点「查询线路」只得到一句「需要先选起点站和终点站」，用户一脸问号。
    var fromUnmatched: Bool {
        guard fromStation == nil else { return false }
        return !fromQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var toUnmatched: Bool {
        guard toStation == nil else { return false }
        return !toQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 必填项还缺什么。按表单从上到下的顺序返回第一个问题。
    var missingRequirement: String? {
        if trainCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "填一下车次号"
        }
        if fromStation == nil {
            return fromUnmatched
                ? "起点「\(fromQuery)」没匹配到车站，请从候选里选一个（可能本地车站表里没有这个站）"
                : "选一下起点站"
        }
        if toStation == nil {
            return toUnmatched
                ? "终点「\(toQuery)」没匹配到车站，请从候选里选一个（可能本地车站表里没有这个站）"
                : "选一下终点站"
        }
        return nil
    }

    /// 回车：优先取唯一精确匹配，否则取第一条候选。
    func commitFromQuery() {
        if let exact = RailData.shared.exactStation(fromQuery) {
            pickFrom(exact)
        } else if let first = fromSuggestions.first {
            pickFrom(first)
        }
    }

    func commitToQuery() {
        if let exact = RailData.shared.exactStation(toQuery) {
            pickTo(exact)
        } else if let first = toSuggestions.first {
            pickTo(first)
        }
    }

    // MARK: - 查站序

    /// 本地是否已有这趟车的站序（内置种子或之前查过）。
    /// 有的话不需要联网，也不需要先选起终点。
    var localRoute: TrainRoute? {
        let code = trainCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !code.isEmpty else { return nil }
        return model.routes[code]
    }

    var hasLocalRoute: Bool { localRoute != nil }

    func fetchRoute() async {
        guard !isFetching else { return }
        let code = trainCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        // 本地已有站序：直接用，不必联网，也不必先选起终点。
        // 种子站序在 AppModel 初始化时已并入 routes，不用再落盘。
        if let cached = localRoute {
            statusMessage = "已用本地站序 · \(cached.stops.count) 个经停站 · \(cached.origin)→\(cached.destination)"
            statusIsError = false
            refreshPreview()
            return
        }

        // 缺什么都点明了说，并聚焦到那个框。
        guard let from = fromStation, let to = toStation else {
            statusMessage = missingRequirement ?? "起终点没选全"
            statusIsError = true
            if trainCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                focusRequest = .train
            } else if fromStation == nil {
                focusRequest = .from
            } else {
                focusRequest = .to
            }
            return
        }

        isFetching = true
        statusMessage = "正在向 12306 查询 \(code) 的经停站…"
        statusIsError = false
        defer { isFetching = false }

        do {
            let route = try await Rail12306.shared.fetchRoute(
                trainCode: code, date: date, from: from, to: to
            )
            model.store(route: route)
            statusMessage = "已取到 \(route.stops.count) 个经停站 · \(route.origin)→\(route.destination)"
            statusIsError = false
            refreshPreview()
        } catch {
            let message = (error as? Rail12306.Failure)?.message ?? error.localizedDescription
            statusMessage = message
            statusIsError = true
        }
    }

    // MARK: - 预览与保存

    func refreshPreview() {
        guard let from = fromStation, let to = toStation else {
            previewPath = nil
            return
        }
        let probe = Trip(id: id, date: date, trainCode: trainCode,
                         fromTelecode: from.telecode, toTelecode: to.telecode,
                         seatClass: seatClass, ticketPrice: nil, note: note)
        let path = RouteResolver.resolve(trip: probe, route: model.route(for: probe))
        previewPath = path
        autofillTimes(from: path)
    }

    /// 站序自带时刻，别让用户去翻票根重复敲。
    /// 只在对应输入框为空时填，用户手填过的一律不动。
    private func autofillTimes(from path: ResolvedPath) {
        if departText.trimmingCharacters(in: .whitespaces).isEmpty,
           let t = path.scheduledDepart {
            departText = t
        }
        if arriveText.trimmingCharacters(in: .whitespaces).isEmpty,
           let t = path.scheduledArrive {
            arriveText = t
        }
    }

    /// 时刻填了但看不懂（不是 HH:mm）。
    var departInvalid: Bool {
        let t = departText.trimmingCharacters(in: .whitespaces)
        return !t.isEmpty && Times.normalize(t) == nil
    }

    var arriveInvalid: Bool {
        let t = arriveText.trimmingCharacters(in: .whitespaces)
        return !t.isEmpty && Times.normalize(t) == nil
    }

    /// 编辑器里的时长提示（跟列表卡片一致）。
    var durationText: String? {
        let a = Times.normalize(departText) ?? previewPath?.scheduledDepart
        let b = Times.normalize(arriveText) ?? previewPath?.scheduledArrive
        return Times.duration(from: a, to: b, arriveDayOffset: previewPath?.arriveDayOffset ?? 0)
    }

    var canSave: Bool {
        fromStation != nil && toStation != nil
            && !trainCode.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func save() {
        guard let from = fromStation, let to = toStation else { return }
        let price = Double(ticketPriceText.trimmingCharacters(in: .whitespaces))
        let trip = Trip(
            id: id,
            date: Dates.startOfDay(date),
            trainCode: trainCode.trimmingCharacters(in: .whitespaces).uppercased(),
            trainModel: trimmedNil(trainModel),
            fromTelecode: from.telecode,
            toTelecode: to.telecode,
            seatClass: seatClass,
            coachNo: trimmedNil(coachNo),
            seatNo: trimmedNil(seatNo),
            seatPosition: trimmedNil(seatPosition),
            departTime: Times.normalize(departText) ?? trimmedNil(departText),
            arriveTime: Times.normalize(arriveText) ?? trimmedNil(arriveText),
            ticketPrice: price,
            note: note
        )
        model.upsert(trip)
        model.selectedTripID = trip.id
        model.editor = nil
        model.showToast("已记录 \(trip.trainCode) · \(from.name)→\(to.name)")
    }

    private func trimmedNil(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    func cancel() {
        model.editor = nil
    }
}
