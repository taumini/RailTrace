import CoreLocation
import Foundation

/// 一个车站。
///
/// 坐标系：GCJ-02。12306 的车站地址接口返回的就是 GCJ-02，
/// 与 Apple 中国区底图坐标系一致，画线时**不需要**再做转换。
/// 依据：取北京南站比对 OpenStreetMap，12306 坐标向东北偏移约 520 m，
/// 正是 GCJ-02 的典型偏移特征（WGS-84 与 OSM 几乎完全重合）。
struct Station: Identifiable, Hashable {

    /// 12306 电码，如 VNP。唯一标识。
    let telecode: String
    /// 站名，不含「站」字，如「北京南」。
    let name: String
    /// 全拼，如 beijingnan。
    let pinyin: String
    /// 首字母缩写，如 bjn。
    let initial: String
    /// 所在城市，如 北京。
    let city: String
    let lon: Double
    let lat: Double
    /// 归一化站名，载入时算一次。搜索每个字都要遍历 3400 站，现场算太浪费。
    let normalizedName: String

    init(telecode: String, name: String, pinyin: String, initial: String,
         city: String, lon: Double, lat: Double) {
        self.telecode = telecode
        self.name = name
        self.pinyin = pinyin
        self.initial = initial
        self.city = city
        self.lon = lon
        self.lat = lat
        self.normalizedName = Station.normalize(name)
    }

    var id: String { telecode }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// 12306 的站名不带「站」，坐标接口带；部分站名还带对齐用的空格（如「贵  阳北」）。
    /// 统一去掉所有空白与尾部「站」，便于与站序表匹配。
    static func normalize(_ name: String) -> String {
        var s = name.components(separatedBy: .whitespacesAndNewlines).joined()
        if s.hasSuffix("站") { s.removeLast() }
        return s
    }
}

/// 车次类型。决定线网配色与统计分组。
enum TrainType: String, CaseIterable {
    case g = "G"        // 高速
    case c = "C"        // 城际
    case d = "D"        // 动车
    case s = "S"        // 市域（贵阳市域、成灌、金山等）
    case z = "Z"        // 直达特快
    case t = "T"        // 特快
    case k = "K"        // 快速
    case other = "普速"  // 普客、临客等

    /// 从车次号推断类型。车次号首字母就是类型。
    static func from(_ code: String) -> TrainType {
        let c = code.uppercased()
        guard let first = c.first else { return .other }
        switch first {
        case "G": return .g
        case "C": return .c
        case "D": return .d
        case "S": return .s
        case "Z": return .z
        case "T": return .t
        case "K": return .k
        default: return .other
        }
    }

    var label: String {
        switch self {
        case .g: return "高速"
        case .c: return "城际"
        case .d: return "动车"
        case .s: return "市域"
        case .z: return "直达特快"
        case .t: return "特快"
        case .k: return "快速"
        case .other: return "普速"
        }
    }

    /// 高速 / 城际归为「高铁」，动车与市域单列，普速类归为「普速」。
    var group: TrainGroup {
        switch self {
        case .g, .c: return .highSpeed
        case .d: return .emu
        case .s: return .suburban
        default: return .conventional
        }
    }
}

enum TrainGroup: String, CaseIterable {
    case highSpeed = "高铁"
    case emu = "动车"
    case suburban = "市域"
    case conventional = "普速"

    var label: String { rawValue }
}
