import Foundation

@MainActor
final class AppModel: ObservableObject {

    static let shared = AppModel()

    enum MainTab: String, CaseIterable {
        case map = "行程图"
        case stats = "统计"
    }

    /// 全部行程，排序规则见 `ordered(_:)`：日期倒序，同一天内发车时刻也倒序。
    @Published private(set) var trips: [Trip] = []
    /// 站序缓存，车次号（大写）→ 站序。
    @Published private(set) var routes: [String: TrainRoute] = [:]

    @Published var selectedTripID: UUID?
    @Published var mainTab: MainTab = .map
    @Published var editor: TripEditorModel?
    @Published var toast: String?

    /// 年份筛选，nil 表示全部。
    @Published var yearFilter: Int?
    /// 车次类型筛选，nil 表示全部。
    @Published var typeFilter: TrainType?
    /// 是否显示站名标签。
    @Published var showStationLabels = true
    /// 递增一次会触发地图重新缩放到全部行程范围。
    @Published var fitToken: Int = 0
    /// 行程或站序内容每变一次就 +1。地图靠它判断要不要重画（只比行程数会漏掉「编辑」）。
    @Published private(set) var revision = 0

    /// 统计「到过车站 / 常去车站」时是否把途经站也算上。
    /// 默认关闭：经停是「路过」不是「到过」，混进去会让数字虚高。
    @Published var includePassThroughStations: Bool {
        didSet {
            guard includePassThroughStations != oldValue else { return }
            UserDefaults.standard.set(includePassThroughStations, forKey: Self.passThroughKey)
        }
    }
    static let passThroughKey = "RailTrace.includePassThroughStations"

    /// 启动时自动检查 GitHub Releases 上的新版本（默认开启）。
    @Published var autoUpdate: Bool {
        didSet {
            guard autoUpdate != oldValue else { return }
            UserDefaults.standard.set(autoUpdate, forKey: Self.autoUpdateKey)
        }
    }
    static let autoUpdateKey = "RailTrace.autoUpdate"

    /// 打开设置窗口。由 AppDelegate 注入（纯 AppKit 宿主没有 SwiftUI 的 Settings scene）。
    var openSettings: (() -> Void)?

    private var toastToken = UUID()

    init() {
        includePassThroughStations = UserDefaults.standard.bool(forKey: Self.passThroughKey)
        autoUpdate = (UserDefaults.standard.object(forKey: Self.autoUpdateKey) as? Bool) ?? true
        trips = ordered(Storage.loadTrips())
        // 内置干线种子打底，用户自己查过的站序覆盖同名车次
        var merged = RailData.shared.seedRoutes
        for (code, route) in Storage.loadRoutes() {
            merged[code] = route
        }
        routes = merged
        if let first = trips.first { selectedTripID = first.id }
    }

    // MARK: - 排序

    /// 列表顺序：**日期倒序，同一天内发车时刻也倒序**。
    /// 即 11-27 排在 11-26 上面；同一天里 14:00 那趟排在 10:00 那趟上面。
    /// 发车时刻缺失时退回站序里的计划时刻，再没有就排在当天末尾（-1）。
    private func ordered(_ list: [Trip]) -> [Trip] {
        list
            .map { (trip: $0, minute: departMinute($0)) }
            .sorted { lhs, rhs in
                if lhs.trip.date != rhs.trip.date { return lhs.trip.date > rhs.trip.date }
                if lhs.minute != rhs.minute { return lhs.minute > rhs.minute }
                return lhs.trip.createdAt > rhs.trip.createdAt
            }
            .map(\.trip)
    }

    private func departMinute(_ trip: Trip) -> Int {
        if let minute = Times.minutes(from: trip.departTime) { return minute }
        let path = RouteResolver.resolve(trip: trip, route: route(for: trip))
        return Times.minutes(from: path.scheduledDepart) ?? -1
    }

    // MARK: - 落盘

    private func save() {
        Storage.saveTrips(trips)
    }

    private func saveRoutes() {
        // 内置种子不落用户文件：否则以后 App 更新种子，会被旧副本盖住
        Storage.saveRoutes(routes.filter { RailData.shared.seedRoutes[$0.key] != $0.value })
    }

    // MARK: - 行程增删改

    func upsert(_ trip: Trip) {
        if let i = trips.firstIndex(where: { $0.id == trip.id }) {
            trips[i] = trip
        } else {
            trips.append(trip)
        }
        trips = ordered(trips)
        revision += 1
        // 第一趟行程入库时自动选中，否则地图不高亮、途经站标签也不生成
        if selectedTripID == nil { selectedTripID = trip.id }
        save()
    }

    func delete(_ id: UUID) {
        trips.removeAll { $0.id == id }
        revision += 1
        if selectedTripID == id { selectedTripID = trips.first?.id }
        save()
    }

    /// 存下一份站序。
    func store(route: TrainRoute) {
        routes[route.trainCode.uppercased()] = route
        revision += 1
        saveRoutes()
    }

    // MARK: - 查询

    var filteredTrips: [Trip] {
        trips.filter { trip in
            if let year = yearFilter, Dates.year(trip.date) != year { return false }
            if let type = typeFilter, trip.type != type { return false }
            return true
        }
    }

    var years: [Int] {
        Array(Set(trips.map { Dates.year($0.date) })).sorted(by: >)
    }

    func station(_ telecode: String) -> Station? {
        RailData.shared.station(telecode)
    }

    func route(for trip: Trip) -> TrainRoute? {
        routes[trip.normalizedCode]
    }

    /// 行程解析出来的路径。站序缺失时退化成起终点直线。
    func path(for trip: Trip) -> ResolvedPath {
        RouteResolver.resolve(trip: trip, route: route(for: trip))
    }

    var selectedTrip: Trip? {
        guard let selectedTripID else { return nil }
        return trips.first { $0.id == selectedTripID }
    }

    // MARK: - 统计

    var stats: RailStats {
        RailStats(trips: filteredTrips,
                  model: self,
                  includePassThrough: includePassThroughStations)
    }

    // MARK: - 编辑器

    func newTrip() {
        editor = TripEditorModel.newTrip(model: self)
    }

    func edit(_ trip: Trip) {
        editor = TripEditorModel.edit(trip, model: self)
    }

    /// 地图缩放到能看全部行程。
    func fitAll() {
        fitToken += 1
    }

    // MARK: - 提示

    func showToast(_ text: String) {
        let token = UUID()
        toastToken = token
        toast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.toastToken == token { self.toast = nil }
        }
    }
}
