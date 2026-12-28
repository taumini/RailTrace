import CoreLocation
import Foundation

/// 一段行程解析出来的路径。
struct ResolvedPath {
    /// 途经站名，按行车顺序。
    var stopNames: [String] = []
    /// 途经站电码。查不到坐标的站会是空串。
    var stopCodes: [String] = []
    /// 途经站坐标。查不到坐标的站不占位。
    var coordinates: [CLLocationCoordinate2D] = []
    /// 估算里程（公里）。按经停站直线距离累加。
    var distanceKm: Double = 0
    /// 里程来源说明。
    var distanceNote: String = ""
    /// 站序里起点站的发车时刻 HH:mm（站序缺失时为 nil）。
    var scheduledDepart: String? = nil
    /// 站序里终点站的到站时刻 HH:mm。
    var scheduledArrive: String? = nil
    /// 站序里到站比发车晚几天：0=当天，1=次日，2=第三天…。
    /// 只看两个 HH:mm 分不出「02:00→03:00」是 1 小时还是 25 小时，得靠站序里跨了几个零点。
    var arriveDayOffset: Int = 0

    var isEmpty: Bool { coordinates.count < 2 }
}

/// 把「行程 + 站序」变成可画的路径。
///
/// 里程口径：按经停站经纬度算直线距离累加，是**估算值**。
///
/// 实测偏差（对照官方里程）：
/// - 京沪高铁 北京南→上海虹桥：估 1221 km，官方 1318 km，低约 7%
/// - 铁路实际走向比直线长，弯道越多偏差越大，普速线可到 10%
///
/// 所以界面上一律标「约 X km」，不要当精确里程用。
/// 要精确里程只能上 OSM 铁路几何（贴轨），那是另一档方案。
enum RouteResolver {

    static func resolve(trip: Trip, route: TrainRoute?, data: RailData = .shared) -> ResolvedPath {
        var path = ResolvedPath()
        let from = data.station(trip.fromTelecode)
        let to = data.station(trip.toTelecode)

        // 没有站序，或站序里找不到起终点 → 退化成两站直线
        guard let route, !route.stops.isEmpty else {
            guard let from, let to else { return path }
            path.stopNames = [from.name, to.name]
            path.stopCodes = [from.telecode, to.telecode]
            path.coordinates = [from.coordinate, to.coordinate]
            path.distanceKm = Geo.distanceKm(from.coordinate, to.coordinate)
            path.distanceNote = "起终点直线估算"
            return path
        }

        let fromIndex = indexOf(route: route, station: from, data: data)
        let toIndex = indexOf(route: route, station: to, data: data)

        guard let fi = fromIndex, let ti = toIndex, fi <= ti else {
            // 起终点顺序反了或者没命中，整条线都画出来
            return wholeRoute(route: route, data: data, fallback: path)
        }

        let slice = Array(route.stops[fi...ti])
        var coords: [CLLocationCoordinate2D] = []
        var names: [String] = []
        var codes: [String] = []
        for stop in slice {
            names.append(stop.name)
            if let s = data.station(named: stop.name) {
                codes.append(s.telecode)
                coords.append(s.coordinate)
            } else {
                codes.append("")
            }
        }

        // 站序里可能有查不到坐标的站，那会漏掉这一站，路径会跳。
        // 至少要有两端坐标才能画线。
        guard coords.count >= 2 else {
            return wholeRoute(route: route, data: data, fallback: path)
        }

        path.stopNames = names
        path.stopCodes = codes
        path.coordinates = coords
        path.scheduledDepart = RouteStop.clean(slice.first?.depart)
        path.scheduledArrive = RouteStop.clean(slice.last?.arrive)
        path.arriveDayOffset = dayOffset(in: slice)
        path.distanceKm = zip(coords, coords.dropFirst()).reduce(0) { $0 + Geo.distanceKm($1.0, $1.1) }
        path.distanceNote = "按经停站估算"
        return path
    }

    /// 沿站序数跨了几个零点：时刻倒退一次就是过了一天。
    /// 两天两夜的普速车会跨两次（20:23 出发、第三天 10:50 到 = 38 小时 27 分）。
    private static func dayOffset(in slice: [RouteStop]) -> Int {
        var offset = 0
        var prev: Int?
        for stop in slice {
            for text in [stop.arrive, stop.depart] {
                guard let minute = Times.minutes(from: text) else { continue }
                if let prev, minute < prev { offset += 1 }
                prev = minute
            }
        }
        return offset
    }

    /// 整条线路（起终站没命中站序时用）。
    private static func wholeRoute(
        route: TrainRoute,
        data: RailData,
        fallback: ResolvedPath
    ) -> ResolvedPath {
        var path = ResolvedPath()
        var coords: [CLLocationCoordinate2D] = []
        var names: [String] = []
        var codes: [String] = []
        for stop in route.stops {
            names.append(stop.name)
            if let s = data.station(named: stop.name) {
                codes.append(s.telecode)
                coords.append(s.coordinate)
            } else {
                codes.append("")
            }
        }
        guard coords.count >= 2 else { return fallback }
        path.stopNames = names
        path.stopCodes = codes
        path.coordinates = coords
        path.distanceKm = zip(coords, coords.dropFirst()).reduce(0) { $0 + Geo.distanceKm($1.0, $1.1) }
        path.distanceNote = "整条线路估算"
        return path
    }

    /// 在站序里定位某个站。优先电码匹配，其次名字匹配。
    private static func indexOf(route: TrainRoute, station: Station?, data: RailData) -> Int? {
        guard let station else { return nil }
        let normalized = station.normalizedName
        var fallback: Int?
        for (i, stop) in route.stops.enumerated() {
            if Station.normalize(stop.name) != normalized { continue }
            // 同名站可能有多个（不同电码），用电码挑最准的
            if let s = data.station(named: stop.name), s.telecode == station.telecode {
                return i
            }
            if fallback == nil { fallback = i }
        }
        return fallback
    }
}
