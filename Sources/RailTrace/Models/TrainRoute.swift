import Foundation

/// 一趟车的经停站序。
///
/// 站名存的是 12306 返回的原始名称（不含「站」字），
/// 坐标统一从 stations.json 按名字反查，不在站序里重复存坐标。
struct TrainRoute: Codable, Hashable {

    /// 车次显示号，如 G531。
    var trainCode: String
    /// 12306 内部车次编号，如 240000G53106。只用于查询，随开行计划变化。
    var trainNo: String?
    /// 始发站名。
    var origin: String
    /// 终到站名。
    var destination: String
    /// 经停站序，按行车顺序。
    var stops: [RouteStop]
    /// 抓取时间。用来判断数据新鲜度。
    var fetchedAt: Date?
}

struct RouteStop: Codable, Hashable {
    /// 站名，不含「站」字。
    var name: String
    /// 到站时刻 HH:mm。始发站为 nil。
    var arrive: String?
    /// 开车时刻 HH:mm。终到站为 nil。
    var depart: String?

    /// 12306 用「----」表示无值。
    static func clean(_ s: String?) -> String? {
        guard let s, !s.isEmpty, s != "----" else { return nil }
        return s
    }
}
