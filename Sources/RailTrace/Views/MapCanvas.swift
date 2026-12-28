import AppKit
import MapKit
import SwiftUI

/// 车次类型对应的线网配色。
///
/// 八个色相必须互相拉开距离：高铁蓝 / 城际青 / 动车橙 / 市域玫红 /
/// 直达橄榄绿 / 特快紫 / 快速棕 / 其他石板灰。
/// 之前高铁蓝和城际浅蓝只差明度，肉眼看不出区别。
extension TrainType {
    var color: NSColor {
        switch self {
        case .g: return NSColor(srgbRed: 0.094, green: 0.325, blue: 0.612, alpha: 1)   // 藏蓝
        case .c: return NSColor(srgbRed: 0.067, green: 0.596, blue: 0.573, alpha: 1)   // 青
        case .d: return NSColor(srgbRed: 0.878, green: 0.514, blue: 0.078, alpha: 1)   // 橙
        case .s: return NSColor(srgbRed: 0.776, green: 0.208, blue: 0.439, alpha: 1)   // 玫红
        case .z: return NSColor(srgbRed: 0.353, green: 0.478, blue: 0.098, alpha: 1)   // 橄榄绿
        case .t: return NSColor(srgbRed: 0.443, green: 0.302, blue: 0.741, alpha: 1)   // 紫
        case .k: return NSColor(srgbRed: 0.635, green: 0.302, blue: 0.161, alpha: 1)   // 棕
        case .other: return NSColor(srgbRed: 0.373, green: 0.400, blue: 0.435, alpha: 1) // 石板灰
        }
    }
}

/// 车站标注。
final class StationAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?
    /// true 表示上下车站（实心点），false 表示途经站（小点）。
    let isEndpoint: Bool

    init(coordinate: CLLocationCoordinate2D, title: String, isEndpoint: Bool) {
        self.coordinate = coordinate
        self.title = title
        self.isEndpoint = isEndpoint
    }
}

/// 折线样式。MKPolyline 本身带不了样式，用关联表存。
struct PolylineStyle {
    var color: NSColor
    var width: CGFloat
    var isSelected: Bool
    /// 纸色描边层：比主线更宽，垫在下面，让线在交叉处也能看清。
    var isHalo: Bool = false
}

/// 面要素样式（省界填充、南海断续线）。
struct ShapeStyle {
    var fill: NSColor?
    var stroke: NSColor?
    var width: CGFloat = 1
}

/// 纸白色：既是海的底色，也是描边和断线用的颜色。
enum MapPaper {
    static let sea = NSColor(srgbRed: 0.988, green: 0.984, blue: 0.973, alpha: 1)
    static let land = NSColor(srgbRed: 0.945, green: 0.929, blue: 0.898, alpha: 1)
    static let provinceStroke = NSColor(srgbRed: 0.788, green: 0.769, blue: 0.722, alpha: 1)
    static let borderStroke = NSColor(srgbRed: 0.451, green: 0.420, blue: 0.365, alpha: 1)
    static let ink = NSColor(srgbRed: 0.145, green: 0.157, blue: 0.180, alpha: 1)
}

/// 铺满全图的一层纸色纱。压在底图之上、边界线与线路之下。
///
/// MapKit 底图没法只留边界、关掉城市名和黑点，所以整张盖成纸白色，
/// 再由 `ChinaGeo` 画省界/国界/断续线。这样既看得见中国轮廓，又没有任何杂字。
final class CanvasVeil: NSObject, MKOverlay {
    var coordinate: CLLocationCoordinate2D {
        MKMapPoint(x: MKMapRect.world.midX, y: MKMapRect.world.midY).coordinate
    }
    var boundingMapRect: MKMapRect { .world }
}

final class CanvasVeilRenderer: MKOverlayRenderer {

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        context.setFillColor(MapPaper.sea.cgColor)
        context.fill(rect(for: mapRect))
    }
}

/// 地图上的缩放指令。SwiftUI 的按钮发信号，NSViewRepresentable 收到后动 MKMapView。
@MainActor
final class MapCommand: ObservableObject {
    enum Kind { case zoomIn, zoomOut }
    @Published private(set) var token = 0
    private(set) var kind: Kind = .zoomIn

    func send(_ kind: Kind) {
        self.kind = kind
        token += 1
    }
}

/// MapKit 封装。SwiftUI 的 Map 在 macOS 上对 polyline 支持弱，直接用 MKMapView。
struct MapCanvas: NSViewRepresentable {

    @ObservedObject var model: AppModel
    @ObservedObject var command: MapCommand

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.showsScale = false
        map.showsCompass = false
        map.showsTraffic = false
        map.showsBuildings = false
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        // 底图只当投影引擎用，整张盖掉；配色与注记都不再重要
        map.mapType = .mutedStandard
        map.appearance = NSAppearance(named: .aqua)
        map.pointOfInterestFilter = .excludingAll
        context.coordinator.installBase(in: map)
        map.register(StationLabelView.self, forAnnotationViewWithReuseIdentifier: "station")
        return map
    }

    func updateNSView(_ map: MKMapView, context: Context) {
        context.coordinator.model = model
        if command.token != context.coordinator.lastCommandToken {
            context.coordinator.lastCommandToken = command.token
            context.coordinator.apply(command.kind, in: map)
        }
        context.coordinator.render(in: map)
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, MKMapViewDelegate {

        var model: AppModel
        var styles: [ObjectIdentifier: PolylineStyle] = [:]
        var shapes: [ObjectIdentifier: ShapeStyle] = [:]
        /// 底图的面/线样式，跟行程线路分开放，避免被重画时清掉。
        private var baseShapes: [ObjectIdentifier: ShapeStyle] = [:]
        private var baseLineStyles: [ObjectIdentifier: PolylineStyle] = [:]
        /// 底图（省界/国界/断续线）的 overlay，重画线路时要留着，也不能参与 fitAll。
        private var baseOverlays = Set<ObjectIdentifier>()
        /// 用来判断是否需要重建图层。
        private var signature: String = ""
        /// 首次画出线路后自动缩放到行程范围，之后不再打扰用户的视角。
        private var hasFitted = false
        /// 上次处理过的 fitToken，用来响应「适应全部」。
        private var lastFitToken = 0
        /// 上次处理过的缩放指令。
        var lastCommandToken = 0

        init(model: AppModel) {
            self.model = model
        }

        // MARK: 底图

        /// 铺纸 + 省界 + 国界 + 南海断续线。只装一次，之后一直在最底下。
        func installBase(in map: MKMapView) {
            let veil = CanvasVeil()
            map.addOverlay(veil, level: .aboveLabels)
            baseOverlays.insert(ObjectIdentifier(veil))

            let geo = ChinaGeo.shared
            for province in geo.provinces {
                for ring in province.rings {
                    let polygon = MKPolygon(coordinates: ring, count: ring.count)
                    baseShapes[ObjectIdentifier(polygon)] = ShapeStyle(
                        fill: MapPaper.land,
                        stroke: MapPaper.provinceStroke,
                        width: 0.8
                    )
                    baseOverlays.insert(ObjectIdentifier(polygon))
                    map.addOverlay(polygon, level: .aboveLabels)
                }
            }

            // 国界：比省界深、粗，单独一条，否则外圈和内部省界一个颜色
            for ring in geo.outline {
                let line = MKPolyline(coordinates: ring, count: ring.count)
                baseLineStyles[ObjectIdentifier(line)] = PolylineStyle(
                    color: MapPaper.borderStroke, width: 1.2, isSelected: false
                )
                baseOverlays.insert(ObjectIdentifier(line))
                map.addOverlay(line, level: .aboveLabels)
            }

            // 南海断续线：数据集里是细长小四边形，直接填充当短划线用
            for dash in geo.dashes {
                let polygon = MKPolygon(coordinates: dash, count: dash.count)
                baseShapes[ObjectIdentifier(polygon)] = ShapeStyle(
                    fill: MapPaper.ink, stroke: MapPaper.ink, width: 0.8
                )
                baseOverlays.insert(ObjectIdentifier(polygon))
                map.addOverlay(polygon, level: .aboveLabels)
            }

            // 没有行程时先给一个全国视角
            if !geo.bounds.isNull {
                map.setVisibleMapRect(
                    geo.bounds,
                    edgePadding: NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20),
                    animated: false
                )
            }
        }

        // MARK: 缩放

        func apply(_ kind: MapCommand.Kind, in map: MKMapView) {
            var region = map.region
            let factor = kind == .zoomIn ? 0.55 : 1.8
            let lat = min(max(region.span.latitudeDelta * factor, 0.02), 32)
            let lon = min(max(region.span.longitudeDelta * factor, 0.02), 56)
            region.span = MKCoordinateSpan(latitudeDelta: lat, longitudeDelta: lon)
            map.setRegion(region, animated: true)
        }

        // MARK: 渲染

        func render(in map: MKMapView) {
            let trips = model.filteredTrips
            let selected = model.selectedTripID
            // 缩放到一定程度才显示途经站标签，否则全国尺度下会糊成一团
            let zoomedIn = map.visibleMapRect.size.width < 1_000_000
            let sig = "\(model.revision)|\(trips.count)|\(selected?.uuidString ?? "-")|\(model.showStationLabels)|\(model.fitToken)|\(zoomedIn)"
            guard sig != signature else { return }
            signature = sig

            styles.removeAll()
            shapes.removeAll()
            // 只清行程线路，底图要留着
            map.removeOverlays(map.overlays.filter { !baseOverlays.contains(ObjectIdentifier($0)) })
            map.removeAnnotations(map.annotations)

            var annotations: [StationAnnotation] = []
            var endpointSeen = Set<String>()
            // 先铺全部描边、再画全部线路。混着加的话，后一趟车的描边会盖住前一趟车的线，
            // 交叉处看起来像被切开。
            var lines: [(MKPolyline, PolylineStyle)] = []

            for trip in trips {
                let path = model.path(for: trip)
                guard path.coordinates.count >= 2 else { continue }
                let isSelected = trip.id == selected
                let width: CGFloat = isSelected ? 5 : 2.2

                // 每趟车都垫一层纸色描边，交叉处才分得清谁上谁下
                let halo = MKPolyline(coordinates: path.coordinates,
                                      count: path.coordinates.count)
                styles[ObjectIdentifier(halo)] = PolylineStyle(
                    color: MapPaper.sea,
                    width: width + (isSelected ? 4 : 2.5),
                    isSelected: isSelected,
                    isHalo: true
                )
                map.addOverlay(halo, level: .aboveLabels)

                let polyline = MKPolyline(coordinates: path.coordinates, count: path.coordinates.count)
                lines.append((polyline, PolylineStyle(
                    color: trip.type.color,
                    width: width,
                    isSelected: isSelected
                )))

                // 上下车站：所有行程都标，选中的行程额外标途经站
                for code in [trip.fromTelecode, trip.toTelecode] {
                    guard let s = model.station(code) else { continue }
                    let key = s.telecode
                    guard !endpointSeen.contains(key) else { continue }
                    endpointSeen.insert(key)
                    annotations.append(StationAnnotation(coordinate: s.coordinate, title: s.name, isEndpoint: true))
                }

                if isSelected, model.showStationLabels, zoomedIn {
                    for code in path.stopCodes where !code.isEmpty {
                        guard let s = model.station(code) else { continue }
                        annotations.append(StationAnnotation(coordinate: s.coordinate, title: s.name, isEndpoint: false))
                    }
                }
            }

            for (line, style) in lines {
                styles[ObjectIdentifier(line)] = style
                map.addOverlay(line, level: .aboveLabels)
            }

            map.addAnnotations(annotations)
            // 首次有数据时缩放到行程范围；用户点了「适应全部」也重缩
            let fitRequested = model.fitToken != lastFitToken
            let hasLines = !styles.isEmpty
            if fitRequested || (!hasFitted && hasLines) {
                lastFitToken = model.fitToken
                fitAll(in: map)
                hasFitted = true
            } else if !hasLines && !annotations.isEmpty {
                map.showAnnotations(annotations, animated: false)
            }
        }

        /// 缩放到能看全部行程。
        func fitAll(in map: MKMapView) {
            var rect = MKMapRect.null
            for overlay in map.overlays where !baseOverlays.contains(ObjectIdentifier(overlay)) {
                rect = rect.union(overlay.boundingMapRect)
            }
            for annotation in map.annotations {
                rect = rect.union(MKMapRect(origin: MKMapPoint(annotation.coordinate),
                                            size: MKMapSize(width: 1, height: 1)))
            }
            guard !rect.isNull, rect.size.width > 0 else { return }
            map.setVisibleMapRect(
                rect,
                edgePadding: NSEdgeInsets(top: 60, left: 60, bottom: 60, right: 60),
                animated: true
            )
        }

        // MARK: MKMapViewDelegate

        /// 缩放级别变化会影响途经站标签的显隐，重画一次。
        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            render(in: mapView)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if overlay is CanvasVeil {
                return CanvasVeilRenderer(overlay: overlay)
            }
            if let polygon = overlay as? MKPolygon {
                let key = ObjectIdentifier(polygon)
                let shape = shapes[key] ?? baseShapes[key]
                let renderer = MKPolygonRenderer(polygon: polygon)
                renderer.fillColor = shape?.fill
                renderer.strokeColor = shape?.stroke
                renderer.lineWidth = shape?.width ?? 0
                renderer.lineJoin = .round
                return renderer
            }
            guard let polyline = overlay as? MKPolyline else {
                return MKOverlayRenderer(overlay: overlay)
            }
            let key = ObjectIdentifier(polyline)
            let style = styles[key] ?? baseLineStyles[key]
                ?? PolylineStyle(color: .systemBlue, width: 2.2, isSelected: false)
            let renderer = MKPolylineRenderer(polyline: polyline)
            renderer.strokeColor = style.color
            renderer.lineWidth = style.width
            renderer.lineJoin = .round
            renderer.lineCap = .round
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let station = annotation as? StationAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "station", for: annotation) as? StationLabelView
                ?? StationLabelView(annotation: annotation, reuseIdentifier: "station")
            view.annotation = annotation
            // 默认的矩形碰撞会让沿线密集的站名互相隐藏
            view.collisionMode = .none
            view.displayPriority = station.isEndpoint ? .required : .defaultLow
            view.canShowCallout = station.isEndpoint
            return view
        }
    }
}

/// 车站标注视图。
///
/// - 上下车站：墨色圆点 + 站名，是图上唯一需要读的文字；
/// - 途经站：只有小号站名。
///
/// 尺寸必须在拿到站名之后才确定，否则 MKMapView 用零尺寸布局，标签就看不见了。
final class StationLabelView: MKAnnotationView {

    private let textField = NSTextField(labelWithString: "")
    private var isEndpoint = false
    private let dotDiameter: CGFloat = 10

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        wantsLayer = true
        textField.lineBreakMode = .byClipping
        textField.isSelectable = false
        addSubview(textField)
        applyFont()
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var annotation: MKAnnotation? {
        didSet { refresh() }
    }

    private func applyFont() {
        if isEndpoint {
            textField.font = .systemFont(ofSize: 11.5, weight: .semibold)
            textField.textColor = NSColor(srgbRed: 0.11, green: 0.13, blue: 0.16, alpha: 1)
            textField.alignment = .left
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.white.withAlphaComponent(0.95)
            shadow.shadowBlurRadius = 2
            shadow.shadowOffset = .zero
            textField.shadow = shadow
        } else {
            textField.font = .systemFont(ofSize: 10, weight: .medium)
            textField.textColor = NSColor(srgbRed: 0.32, green: 0.35, blue: 0.39, alpha: 0.85)
            textField.alignment = .center
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.white.withAlphaComponent(0.9)
            shadow.shadowBlurRadius = 2
            shadow.shadowOffset = .zero
            textField.shadow = shadow
        }
    }

    private func refresh() {
        guard let station = annotation as? StationAnnotation else { return }
        isEndpoint = station.isEndpoint
        applyFont()
        textField.stringValue = station.title ?? ""
        let text = textField.sizeThatFits(.zero)
        let leading: CGFloat = isEndpoint ? dotDiameter + 5 : 0
        let width = leading + ceil(text.width) + 4
        let height = max(ceil(text.height) + 2, dotDiameter + 4)
        frame = NSRect(x: frame.origin.x, y: frame.origin.y, width: width, height: height)
        // 圆点（而不是整个视图）对准坐标
        centerOffset = NSPoint(x: (width / 2) - (dotDiameter / 2), y: 0)
        needsLayout = true
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let leading: CGFloat = isEndpoint ? dotDiameter + 5 : 0
        let textHeight = textField.sizeThatFits(.zero).height
        textField.frame = NSRect(x: leading, y: (bounds.height - textHeight) / 2,
                                 width: bounds.width - leading, height: textHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isEndpoint else { return }
        let rect = NSRect(x: 0, y: (bounds.height - dotDiameter) / 2,
                          width: dotDiameter, height: dotDiameter)
        let path = NSBezierPath(ovalIn: rect)
        NSColor.white.setFill()
        path.fill()
        // 白环 + 墨芯，白底图上也能压住线头
        NSColor(srgbRed: 0.11, green: 0.13, blue: 0.16, alpha: 1).setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2)).fill()
    }
}
