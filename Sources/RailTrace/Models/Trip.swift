import Foundation

/// 一次乘车记录。
///
/// 只存「车次号 + 起终站 + 日期」，**不存几何**。
/// 几何与里程在渲染时由站序表现算，站序更新时历史数据自动跟着变。
struct Trip: Identifiable, Codable, Hashable {

    var id: UUID = UUID()
    /// 乘车日期（按当天零点存）。
    var date: Date
    /// 车次显示号，如 G531。
    var trainCode: String
    /// 车型，如 CR400AF / CRH380B / 25T。可空。
    var trainModel: String? = nil
    /// 起点站电码。
    var fromTelecode: String
    /// 终点站电码。
    var toTelecode: String
    /// 席别，如 二等座。
    var seatClass: String
    /// 车厢号，如 03 或 3。
    var coachNo: String?
    /// 座位号，如 12A / 05 上铺。
    var seatNo: String?
    /// 座位位置：靠窗 / 中间 / 过道。可空。
    var seatPosition: String? = nil
    /// 起点站发车时刻 HH:mm。
    var departTime: String?
    /// 终点站到站时刻 HH:mm。
    var arriveTime: String?
    /// 票价（元）。可空。
    var ticketPrice: Double?
    /// 备注。
    var note: String
    var createdAt: Date = Date()

    var type: TrainType { TrainType.from(trainCode) }

    /// 车厢 + 座位 + 位置拼成一行，都没有时返回 nil。
    var coachSeatText: String? {
        var parts: [String] = []
        if let coach = coachNo, !coach.isEmpty { parts.append("\(coach) 车") }
        if let seat = seatNo, !seat.isEmpty { parts.append(seat) }
        if let position = seatPosition, !position.isEmpty { parts.append(position) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// 车次号去掉首尾空格并转大写，便于匹配。
    var normalizedCode: String {
        trainCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

/// 常见席别。
enum SeatClass {
    static let all = [
        "商务座", "特等座", "一等座", "二等座",
        "硬座", "软座", "硬卧", "软卧", "动卧", "无座", "其他",
    ]
}

/// 座位位置。空字符串表示不填（卧铺、无座之类没有意义）。
enum SeatPosition {
    static let all = ["靠窗", "中间", "过道"]
}

/// 常见车型，只用来给输入框做候选，用户可以随便填。
enum TrainModel {
    static let common = [
        "CR400AF", "CR400BF", "CR300AF", "CR300BF",
        "CRH380A", "CRH380B", "CRH380D", "CRH2A", "CRH3C", "CRH5A", "CRH6A",
        "CR200J", "25T", "25G", "25K",
    ]
}
