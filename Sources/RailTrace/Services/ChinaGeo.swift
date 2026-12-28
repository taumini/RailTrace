import MapKit

/// 中国行政边界底图（省界 + 国界 + 南海断续线）。
///
/// MapKit 自带底图没法只留边界、关掉城市名和黑点，所以这里自己铺一层：
/// 数据来自高德/DataV 的行政区边界（`Scripts/build_china_geo.py` 简化后内嵌），
/// 底图整张盖成纸白色，稿面只由这些边界和行程线路构成。
enum ChinaGeo {

    struct Province {
        let name: String
        /// 每个环是一条闭合折线（第一个点会由 MKPolygon 自动闭合）。
        let rings: [[CLLocationCoordinate2D]]
    }

    struct Base {
        var provinces: [Province] = []
        var outline: [[CLLocationCoordinate2D]] = []
        /// 南海断续线的短划线，按填充多边形画。
        var dashes: [[CLLocationCoordinate2D]] = []
        /// 覆盖全国的矩形，用于初始视角。
        var bounds: MKMapRect = MKMapRect.null
    }

    static let shared: Base = load()

    private static func load() -> Base {
        guard let url = RailData.resourceURL(named: "china_geo"),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return Base() }

        var base = Base()

        if let provinces = root["provinces"] as? [[String: Any]] {
            for item in provinces {
                guard let rings = item["rings"] as? [[[Double]]] else { continue }
                let parsed = rings.compactMap(coords(from:))
                guard !parsed.isEmpty else { continue }
                base.provinces.append(Province(name: item["name"] as? String ?? "", rings: parsed))
            }
        }

        if let outline = root["outline"] as? [[[Double]]] {
            base.outline = outline.compactMap(coords(from:))
        }
        if let dashes = root["dashend"] as? [[[Double]]] {
            base.dashes = dashes.compactMap(coords(from:))
        }

        var rect = MKMapRect.null
        for ring in base.outline {
            for c in ring {
                rect = rect.union(MKMapRect(origin: MKMapPoint(c), size: MKMapSize(width: 1, height: 1)))
            }
        }
        base.bounds = rect.isNull ? MKMapRect.world : rect
        return base
    }

    private static func coords(from ring: [[Double]]) -> [CLLocationCoordinate2D]? {
        var out: [CLLocationCoordinate2D] = []
        out.reserveCapacity(ring.count)
        for pair in ring where pair.count >= 2 {
            out.append(CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0]))
        }
        return out.count >= 3 ? out : nil
    }
}
