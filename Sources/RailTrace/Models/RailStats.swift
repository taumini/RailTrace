import Foundation

/// 统计口径：
/// - 总里程 = 各行程估算里程之和（按经停站直线距离累加）
/// - 里程区间分布：参考航空 App 的「飞行时间」分布，铁路对应的是里程档位
/// - 到过车站 / 常去车站：默认只算每趟的起点站与终点站，
///   是否把途经站也算上由 `includePassThrough` 决定（设置里可切）。
struct RailStats {

    var tripCount: Int = 0
    var totalKm: Double = 0
    var longestKm: Double = 0
    var longestTrip: Trip?
    var shortestKm: Double = 0
    var shortestTrip: Trip?
    /// 乘车时长之最（分钟）。
    var longestDurationMinutes: Int = 0
    var longestDurationTrip: Trip?
    var shortestDurationMinutes: Int = 0
    var shortestDurationTrip: Trip?
    var cityCount: Int = 0
    var cities: [(name: String, count: Int)] = []
    var typeCounts: [(type: TrainType, count: Int)] = []
    var groupCounts: [(group: TrainGroup, count: Int)] = []
    var distanceBuckets: [(label: String, count: Int)] = []
    var stationCount: Int = 0
    var topStations: [(name: String, count: Int)] = []
    /// 坐过的车型，按次数倒序。
    var modelCounts: [(model: String, count: Int)] = []
    /// 本份统计是否把经停站算进了车站口径，界面上要如实标注。
    var includesPassThrough = false

    @MainActor
    init(trips: [Trip], model: AppModel, includePassThrough: Bool = false) {
        tripCount = trips.count
        includesPassThrough = includePassThrough

        var stationCounts: [String: Int] = [:]
        var cityCounts: [String: Int] = [:]
        var typeDict: [TrainType: Int] = [:]
        var groupDict: [TrainGroup: Int] = [:]
        var bucketDict: [Int: Int] = [:]
        var modelDict: [String: Int] = [:]

        for trip in trips {
            let path = model.path(for: trip)
            totalKm += path.distanceKm
            if path.distanceKm > longestKm {
                longestKm = path.distanceKm
                longestTrip = trip
            }
            // 里程为 0 说明站序没查到、退化了，不能当「最短一趟」，
            // 否则最短永远是那趟查不到线路的车。
            if path.distanceKm > 0, path.distanceKm < shortestKm || shortestTrip == nil {
                shortestKm = path.distanceKm
                shortestTrip = trip
            }

            // 车型统计：大小写与首尾空格不影响归并，但保留用户输入的原样显示
            if let model = trip.trainModel?.trimmingCharacters(in: .whitespacesAndNewlines),
               !model.isEmpty {
                modelDict[model.uppercased(), default: 0] += 1
            }

            // 时长之最：用票面时刻，缺了退回站序计划时刻
            let depart = trip.departTime ?? path.scheduledDepart
            let arrive = trip.arriveTime ?? path.scheduledArrive
            if let gap = Times.gapMinutes(from: depart, to: arrive,
                                          arriveDayOffset: path.arriveDayOffset) {
                if longestDurationTrip == nil || gap > longestDurationMinutes {
                    longestDurationMinutes = gap
                    longestDurationTrip = trip
                }
                if shortestDurationTrip == nil || gap < shortestDurationMinutes {
                    shortestDurationMinutes = gap
                    shortestDurationTrip = trip
                }
            }

            typeDict[trip.type, default: 0] += 1
            groupDict[trip.type.group, default: 0] += 1
            bucketDict[RailStats.bucket(for: path.distanceKm), default: 0] += 1

            // 车站口径：默认只认这趟车的起点与终点。
            // 经停站属于「路过」而不是「到过」，混进去会让「到过车站」虚高，
            // 也会让「常去车站」被干线大站的经停刷屏。
            if includePassThrough {
                for name in path.stopNames where !name.isEmpty {
                    stationCounts[name, default: 0] += 1
                }
            } else {
                var endpoints = Set<String>()
                for code in [trip.fromTelecode, trip.toTelecode] {
                    if let station = model.station(code), !station.name.isEmpty {
                        endpoints.insert(station.name)
                    }
                }
                for name in endpoints {
                    stationCounts[name, default: 0] += 1
                }
            }

            // 一趟车在同一城市内起终，城市只算一次
            var tripCities = Set<String>()
            if let s = model.station(trip.fromTelecode), !s.city.isEmpty {
                tripCities.insert(s.city)
            }
            if let s = model.station(trip.toTelecode), !s.city.isEmpty {
                tripCities.insert(s.city)
            }
            for city in tripCities {
                cityCounts[city, default: 0] += 1
            }
        }

        cityCount = cityCounts.count

        let cityList: [(name: String, count: Int)] = cityCounts
            .map { (name: $0.key, count: $0.value) }
        cities = cityList.sorted { lhs, rhs in
            lhs.count == rhs.count ? lhs.name < rhs.name : lhs.count > rhs.count
        }

        var typeList: [(type: TrainType, count: Int)] = []
        for type in TrainType.allCases {
            let count = typeDict[type] ?? 0
            if count > 0 { typeList.append((type, count)) }
        }
        typeCounts = typeList

        var groupList: [(group: TrainGroup, count: Int)] = []
        for group in TrainGroup.allCases {
            let count = groupDict[group] ?? 0
            if count > 0 { groupList.append((group, count)) }
        }
        groupCounts = groupList

        let modelList: [(model: String, count: Int)] = modelDict
            .map { (model: $0.key, count: $0.value) }
        modelCounts = modelList.sorted { lhs, rhs in
            lhs.count == rhs.count ? lhs.model < rhs.model : lhs.count > rhs.count
        }

        var buckets: [(label: String, count: Int)] = []
        for (index, label) in RailStats.bucketLabels.enumerated() {
            buckets.append((label, bucketDict[index] ?? 0))
        }
        distanceBuckets = buckets

        let stationList: [(name: String, count: Int)] = stationCounts
            .map { (name: $0.key, count: $0.value) }
        let sortedStations = stationList.sorted { lhs, rhs in
            lhs.count == rhs.count ? lhs.name < rhs.name : lhs.count > rhs.count
        }
        topStations = Array(sortedStations.prefix(20))
        stationCount = stationCounts.count
    }

    /// 里程档位。参考航空 App 的「飞行时间」分布习惯。
    static let bucketLabels = ["<100 km", "100-300", "300-800", "800-1500", "1500+"]

    static func bucket(for km: Double) -> Int {
        switch km {
        case ..<100: return 0
        case ..<300: return 1
        case ..<800: return 2
        case ..<1500: return 3
        default: return 4
        }
    }
}
