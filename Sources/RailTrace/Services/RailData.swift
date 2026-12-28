import Foundation

/// 车站索引。读取 Resources/stations.json（由 Scripts/fetch_stations.py 生成）。
///
/// JSON 结构：电码 → [名称, 拼音, 首字母, 城市, 经度, 纬度]
final class RailData {

    static let shared = RailData()

    /// 电码 → 车站
    private(set) var stations: [String: Station] = [:]
    /// 归一化站名 → 车站列表（同名同站名的会有多个，比如不同线路的「北站」）
    private(set) var byName: [String: [Station]] = [:]
    /// 内置干线站序种子（Resources/train_routes.json），车次号（大写）→ 站序。
    /// 用户自己查过的站序会覆盖这里的。
    private(set) var seedRoutes: [String: TrainRoute] = [:]

    private(set) var loadError: String?

    private init() {
        load()
        loadSeedRoutes()
    }

    // MARK: - 载入

    private func load() {
        guard let url = RailData.resourceURL(named: "stations") else {
            loadError = "找不到 stations.json"
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            loadError = "stations.json 读取失败"
            return
        }
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: [Any]] else {
            loadError = "stations.json 格式不对"
            return
        }
        for (code, fields) in raw {
            guard fields.count >= 6,
                  let name = fields[0] as? String,
                  let pinyin = fields[1] as? String,
                  let initial = fields[2] as? String,
                  let city = fields[3] as? String,
                  let lon = fields[4] as? Double,
                  let lat = fields[5] as? Double
            else { continue }
            let station = Station(telecode: code, name: name, pinyin: pinyin,
                                  initial: initial, city: city, lon: lon, lat: lat)
            stations[code] = station
            byName[station.normalizedName, default: []].append(station)
        }
    }

    /// 资源文件查找顺序：
    /// 1. App 包内（正式运行时）
    /// 2. RAILTRACE_RESOURCES 指定目录（开发时）
    /// 3. 源码树 Resources 目录（swift run 时）
    static func resourceURL(named name: String) -> URL? {
        let ext = "json"
        if let u = Bundle.main.url(forResource: name, withExtension: ext) { return u }
        if let dir = ProcessInfo.processInfo.environment["RAILTRACE_RESOURCES"], !dir.isEmpty {
            let u = URL(fileURLWithPath: dir).appendingPathComponent("\(name).\(ext)")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        // #filePath 是编译期源码路径，swift run 时用它回溯到项目根
        let source = URL(fileURLWithPath: #filePath)
        let root = source.deletingLastPathComponent()   // Services
            .deletingLastPathComponent()                // RailTrace
            .deletingLastPathComponent()                // Sources
            .deletingLastPathComponent()                // 项目根
        let u = root.appendingPathComponent("Resources/\(name).\(ext)")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    // MARK: - 查询

    func station(_ telecode: String) -> Station? {
        stations[telecode]
    }

    /// 按站名取站。同名可能多个。
    func stations(named name: String) -> [Station] {
        byName[Station.normalize(name)] ?? []
    }

    /// 站名完全匹配时取站。
    /// 同名站有多个（不同线路的「北站」之类）时返回 nil —— 让用户自己挑，别瞎猜。
    func exactStation(_ name: String) -> Station? {
        let hits = stations(named: name)
        return hits.count == 1 ? hits[0] : nil
    }

    /// 站名 → 站。同名站有多个时取第一个。
    func station(named name: String) -> Station? {
        stations(named: name).first
    }

    /// 搜索车站：支持中文名、全拼、首字母、城市名。
    func search(_ text: String) -> [Station] {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let lower = q.lowercased()
        let normalized = Station.normalize(q)

        var exact: [Station] = []
        var prefix: [Station] = []
        var contains: [Station] = []
        var pinyinPrefix: [Station] = []
        var initialPrefix: [Station] = []

        for station in stations.values {
            let name = station.normalizedName
            if name == normalized {
                exact.append(station)
            } else if name.hasPrefix(normalized) {
                prefix.append(station)
            } else if name.contains(normalized) {
                contains.append(station)
            } else if station.pinyin.hasPrefix(lower) {
                pinyinPrefix.append(station)
            } else if station.initial.hasPrefix(lower) {
                initialPrefix.append(station)
            }
        }

        let result = exact + prefix + pinyinPrefix + initialPrefix + contains
        // 稳定排序：先按名称拼音，再按城市
        return result.sorted {
            let byName = $0.name.localizedStandardCompare($1.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return $0.telecode < $1.telecode
        }
    }

    // MARK: - 内置站序种子

    private func loadSeedRoutes() {
        guard let url = RailData.resourceURL(named: "train_routes") else { return }
        guard let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(Storage.RouteFile.self, from: data) else { return }
        for route in file.routes where !route.trainCode.isEmpty {
            seedRoutes[route.trainCode.uppercased()] = route
        }
    }
}
