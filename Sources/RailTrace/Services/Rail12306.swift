import Foundation

/// 12306 直连接口。
///
/// **只用于「按需查一趟车的经停站」，不做批量抓取。**
///
/// 踩过的坑，都写在对应方法上：
/// 1. leftTicket 的路径带随机大写后缀（queryG / queryA …），
///    首次请求会返回 `{"c_url":"leftTicket/queryG"}`，必须按它重试。
/// 2. queryByTrainNo 的 from/to 要传**车次的始发站与终到站**，
///    不是用户自己的乘车区间。传错直接返回空。
/// 3. train_no 随开行计划变化，**历史日期的车次查不到**，
///    只能退回用当前径路近似。
final class Rail12306 {

    static let shared = Rail12306()

    struct Failure: Swift.Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 25
        return URLSession(configuration: config)
    }()

    /// 请求间隔下限，别把人家接口打疼。
    private let minInterval: TimeInterval = 1.2
    private var lastRequestAt: Date = .distantPast
    private var sessionReady = false

    private let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"

    // MARK: - 对外

    /// 查一趟车的经停站序。
    ///
    /// - Parameters:
    ///   - trainCode: 车次显示号，如 G531。
    ///   - date: 乘车日期。
    ///   - from: 起点站。用来定位车次。
    ///   - to: 终点站。用来定位车次。
    ///   - allowApproximation: 查不到时是否回退到当前运行图。
    func fetchRoute(
        trainCode: String,
        date: Date,
        from: Station,
        to: Station,
        allowApproximation: Bool = true
    ) async throws -> TrainRoute {
        let code = trainCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !code.isEmpty else { throw Failure(message: "车次号为空") }

        // 先按用户所选日期查，最准。
        if let route = try? await route(for: code, date: date, from: from, to: to) {
            return route
        }

        guard allowApproximation else {
            throw Failure(message: "没查到车次 \(code)（\(Dates.dayString(date)) \(from.name)→\(to.name)）。")
        }

        // 回退：leftTicket 只返回**当前还有余票**的车次，
        // 临近发车或当日售罄的车次根本查不到。
        // 而径路是车次的属性、不是日期的属性，所以换一天取径路即可。
        let today = Dates.startOfDay(Date())
        for offset in 0..<14 {
            guard let candidate = Calendar.current.date(byAdding: .day, value: offset, to: today) else { continue }
            guard candidate != Dates.startOfDay(date) else { continue }
            if let route = try? await route(for: code, date: candidate, from: from, to: to) {
                return route
            }
        }

        throw Failure(message: "没查到车次 \(code)。该日区间内可能没有这趟车，或起点终点选错了。")
    }

    /// 在指定日期查某车次，并取它的站序。
    private func route(for code: String, date: Date, from: Station, to: Station) async throws -> TrainRoute {
        let trains = try await queryTrains(from: from, to: to, date: date)
        guard let hit = trains.first(where: { $0.code == code }) else {
            throw Failure(message: "该日区间内没有 \(code) 次车")
        }
        return try await fetchStops(
            trainNo: hit.trainNo,
            trainCode: code,
            date: date,
            startTelecode: hit.startTelecode,
            endTelecode: hit.endTelecode
        )
    }

    // MARK: - 会话

    /// 先访问 init 拿 Cookie，否则接口会 302。
    private func ensureSession() async throws {
        if sessionReady { return }
        var request = URLRequest(url: URL(string: "https://kyfw.12306.cn/otn/leftTicket/init")!)
        request.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://kyfw.12306.cn/otn/leftTicket/init", forHTTPHeaderField: "Referer")
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw Failure(message: "12306 会话初始化失败")
        }
        sessionReady = true
    }

    // MARK: - 车次列表

    private struct TrainHit {
        var code: String        // 显示号 G531
        var trainNo: String     // 内部编号 240000G53106
        var startTelecode: String  // 车次始发站
        var endTelecode: String    // 车次终到站
    }

    private func queryTrains(from: Station, to: Station, date: Date) async throws -> [TrainHit] {
        try await ensureSession()
        let day = Dates.dayString(date)
        let query = "leftTicketDTO.train_date=\(day)"
            + "&leftTicketDTO.from_station=\(from.telecode)"
            + "&leftTicketDTO.to_station=\(to.telecode)"
            + "&purpose_codes=ADULT"

        var path = "query"
        var result: [TrainHit] = []

        for _ in 0..<2 {
            try await throttle()
            var request = URLRequest(url: URL(string: "https://kyfw.12306.cn/otn/leftTicket/\(path)?\(query)")!)
            request.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
            request.setValue("https://kyfw.12306.cn/otn/leftTicket/init", forHTTPHeaderField: "Referer")

            let (data, _) = try await session.data(for: request)
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw Failure(message: "车次查询返回格式不对")
            }
            // 路径带随机后缀，首个响应会给出真实路径
            if let cURL = json["c_url"] as? String, json["data"] == nil {
                path = cURL
                continue
            }
            guard let payloadData = json["data"] as? [String: Any] else {
                throw Failure(message: "车次查询失败：\(json["messages"] as? String ?? "未知原因")")
            }
            guard let rows = payloadData["result"] as? [String] else {
                result = []
                break
            }
            result = rows.compactMap(Rail12306.parseTrainRow)
            break
        }

        return result
    }

    /// 解析 leftTicket 的一行。字段是竖线分隔的定长数组。
    private static func parseTrainRow(_ row: String) -> TrainHit? {
        let f = row.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard f.count > 7 else { return nil }
        let code = f[3].trimmingCharacters(in: .whitespaces)
        guard !code.isEmpty else { return nil }
        return TrainHit(
            code: code,
            trainNo: f[2],
            startTelecode: f[4],
            endTelecode: f[5]
        )
    }

    // MARK: - 经停站序

    private func fetchStops(
        trainNo: String,
        trainCode: String,
        date: Date,
        startTelecode: String,
        endTelecode: String
    ) async throws -> TrainRoute {
        let day = Dates.dayString(date)

        try await throttle()
        var components = URLComponents()
        components.scheme = "https"
        components.host = "kyfw.12306.cn"
        components.path = "/otn/czxx/queryByTrainNo"
        components.queryItems = [
            URLQueryItem(name: "train_no", value: trainNo),
            URLQueryItem(name: "from_station_telecode", value: startTelecode),
            URLQueryItem(name: "to_station_telecode", value: endTelecode),
            URLQueryItem(name: "depart_date", value: day),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://kyfw.12306.cn/otn/leftTicket/init", forHTTPHeaderField: "Referer")

        let (data, _) = try await session.data(for: request)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = json["data"] as? [String: Any],
              let rows = payload["data"] as? [[String: Any]]
        else {
            throw Failure(message: "站序查询失败")
        }
        guard !rows.isEmpty else {
            throw Failure(message: "没查到 \(trainCode) 的站序")
        }

        let stops = rows
            .map { row -> (no: Int, stop: RouteStop) in
                let name = (row["station_name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                let no = Int((row["station_no"] as? String ?? "0")) ?? 0
                return (no, RouteStop(
                    name: Station.normalize(name),
                    arrive: RouteStop.clean(row["arrive_time"] as? String),
                    depart: RouteStop.clean(row["start_time"] as? String)
                ))
            }
            .sorted { $0.no < $1.no }
            .map(\.stop)

        let first = rows.first
        return TrainRoute(
            trainCode: (first?["station_train_code"] as? String).map { Station.normalize($0) } ?? trainCode,
            trainNo: trainNo,
            origin: Station.normalize((first?["start_station_name"] as? String) ?? stops.first?.name ?? ""),
            destination: Station.normalize((first?["end_station_name"] as? String) ?? stops.last?.name ?? ""),
            stops: stops,
            fetchedAt: Date()
        )
    }

    // MARK: - 工具

    private func throttle() async throws {
        let wait = minInterval - Date().timeIntervalSince(lastRequestAt)
        if wait > 0 {
            try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
        lastRequestAt = Date()
    }
}
