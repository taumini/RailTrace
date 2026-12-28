import Foundation

/// 落盘。数据目录可用 RAILTRACE_DATA_DIR 指到别处（测试时指向 /tmp）。
enum Storage {

    /// 数据目录。测试时用 RAILTRACE_DATA_DIR 指到 /tmp，物理上碰不到真实数据。
    static var rootDirectory: URL {
        if let p = ProcessInfo.processInfo.environment["RAILTRACE_DATA_DIR"], !p.isEmpty {
            return URL(fileURLWithPath: p, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("RailTrace", isDirectory: true)
    }

    static var tripsURL: URL { rootDirectory.appendingPathComponent("data.json") }
    static var routesURL: URL { rootDirectory.appendingPathComponent("routes.json") }

    static func ensureDirectory() {
        try? FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
    }

    // MARK: - 行程

    struct TripFile: Codable {
        var schemaVersion: Int = 1
        var trips: [Trip] = []
    }

    static func loadTrips() -> [Trip] {
        ensureDirectory()
        guard let data = try? Data(contentsOf: tripsURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let file = try? decoder.decode(TripFile.self, from: data) {
            return file.trips
        }
        // 兜底：整份解析失败时尽量抢救数组，别让用户的数据直接消失
        if let arr = try? decoder.decode([Trip].self, from: data) {
            return arr
        }
        return []
    }

    static func saveTrips(_ trips: [Trip]) {
        ensureDirectory()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(TripFile(trips: trips)) else { return }
        try? data.write(to: tripsURL, options: .atomic)
    }

    // MARK: - 站序缓存

    struct RouteFile: Codable {
        var schemaVersion: Int = 1
        var routes: [TrainRoute] = []
    }

    static func loadRoutes() -> [String: TrainRoute] {
        ensureDirectory()
        guard let data = try? Data(contentsOf: routesURL) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let file = try? decoder.decode(RouteFile.self, from: data) {
            return Dictionary(file.routes.map { ($0.trainCode.uppercased(), $0) }) { a, _ in a }
        }
        return [:]
    }

    static func saveRoutes(_ routes: [String: TrainRoute]) {
        ensureDirectory()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let file = RouteFile(routes: routes.values.sorted { $0.trainCode < $1.trainCode })
        guard let data = try? encoder.encode(file) else { return }
        try? data.write(to: routesURL, options: .atomic)
    }
}
