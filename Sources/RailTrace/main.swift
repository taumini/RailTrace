import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    private var window: NSWindow?
    private var settingsWindow: NSWindow?
    private var updateWindow: NSWindow?
    private let model = AppModel.shared
    private let updater = Updater.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        makeWindow()
        applyDebugHooks()
        updater.onUpdateFound = { [weak self] info in self?.showUpdatePrompt(info) }
        // 不常驻菜单栏：只在启动 3 秒后自动检查一次；关闭自动更新时不请求
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.updater.autoCheckOnLaunch()
        }
    }

    /// 调试入口，仅用于本机截图与验证，不影响正常使用。
    private func applyDebugHooks() {
        let env = ProcessInfo.processInfo.environment
        if env["RAILTRACE_DEBUG_SEED"] == "1" {
            seedSampleTrips()
        }
        if let code = env["RAILTRACE_DEBUG_FETCH"], !code.isEmpty {
            Task { await debugFetch(code,
                                    from: env["RAILTRACE_DEBUG_FROM"] ?? "北京南",
                                    to: env["RAILTRACE_DEBUG_TO"] ?? "上海虹桥") }
        }
        if env["RAILTRACE_DEBUG_CLICK"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.debugClickTest()
            }
        }
        // 看设置窗口 / 对比两种车站口径时用
        if let flag = env["RAILTRACE_DEBUG_PASSTHROUGH"] {
            model.includePassThroughStations = (flag == "1")
        }
        if env["RAILTRACE_DEBUG_SETTINGS"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                self?.openSettings()
            }
        }
        // 调试：把主窗口临时拉高，方便一屏看完统计页
        if let raw = env["RAILTRACE_DEBUG_WINSIZE"],
           let height = Double(raw), height > 600, let window {
            window.setContentSize(NSSize(width: window.frame.width, height: height))
        }
        // 只打数字，验证两种车站口径的差异
        if env["RAILTRACE_DEBUG_STATSLOG"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self else { return }
                let stats = self.model.stats
                NSLog("DBG stats 含经停=%@ 行程=%d 到过车站=%d 覆盖城市=%d top=%@",
                      stats.includesPassThrough ? "Y" : "N", stats.tripCount,
                      stats.stationCount, stats.cityCount,
                      stats.topStations.prefix(5).map { "\($0.name)×\($0.count)" }
                        .joined(separator: " "))
                NSLog("DBG extremes 最长=%@ %.0fkm 最短=%@ %.0fkm",
                      stats.longestTrip?.trainCode ?? "nil", stats.longestKm,
                      stats.shortestTrip?.trainCode ?? "nil", stats.shortestKm)
                NSLog("DBG times 最长=%@ %d分 最短=%@ %d分 车型=%@",
                      stats.longestDurationTrip?.trainCode ?? "nil", stats.longestDurationMinutes,
                      stats.shortestDurationTrip?.trainCode ?? "nil", stats.shortestDurationMinutes,
                      stats.modelCounts.map { "\($0.model)×\($0.count)" }.joined(separator: " "))
                NSLog("DBG order %@",
                      self.model.trips.prefix(6)
                        .map { "\(Dates.monthDay($0.date)) \($0.departTime ?? "-") \($0.trainCode)" }
                        .joined(separator: " | "))
            }
        }
        guard let mode = env["RAILTRACE_DEBUG_EDITOR"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self else { return }
            switch mode {
            case "new":
                self.model.newTrip()
            case "stats":
                self.model.mainTab = .stats
            case "editfirst":
                // 编辑第一条行程，验证车厢/座位/时刻能回填
                if let first = self.model.filteredTrips.first {
                    self.model.edit(first)
                }
            case "newfilled":
                // 预填车次与起终点，验证「查询线路」按钮的可点状态
                // RAILTRACE_DEBUG_CODE / _FROM / _TO 可覆盖默认值
                self.model.newTrip()
                guard let editor = self.model.editor else { return }
                editor.trainCode = env["RAILTRACE_DEBUG_CODE"] ?? "D185"
                if let s = RailData.shared.station(named: env["RAILTRACE_DEBUG_FROM"] ?? "成都东") {
                    editor.fromQuery = s.name
                    editor.fromStation = s
                }
                if let s = RailData.shared.station(named: env["RAILTRACE_DEBUG_TO"] ?? "西宁") {
                    editor.toQuery = s.name
                    editor.toStation = s
                }
                editor.refreshPreview()
            case "typed":
                // 模拟「手动敲了站名但没点候选」：验证输入即选中
                self.model.newTrip()
                guard let editor = self.model.editor else { return }
                editor.trainCode = env["RAILTRACE_DEBUG_CODE"] ?? "D185"
                editor.fromQuery = env["RAILTRACE_DEBUG_FROM"] ?? "成都东"
                editor.fromQueryChanged()
                editor.toQuery = env["RAILTRACE_DEBUG_TO"] ?? "西宁"
                editor.toQueryChanged()
                editor.refreshPreview()
            case "fetchnow":
                // 填好后立刻点「查询线路」，走真实的编辑器查询路径
                self.model.newTrip()
                guard let editor = self.model.editor else { return }
                editor.trainCode = env["RAILTRACE_DEBUG_CODE"] ?? "S5412"
                editor.fromQuery = env["RAILTRACE_DEBUG_FROM"] ?? "开阳"
                editor.fromQueryChanged()
                editor.toQuery = env["RAILTRACE_DEBUG_TO"] ?? "花溪大学城"
                editor.toQueryChanged()
                editor.refreshPreview()
                Task { await editor.fetchRoute() }
            case "fetchsave":
                // 查询 → 保存 → 回主界面，验证地图能画出这条线
                self.model.newTrip()
                guard let editor = self.model.editor else { return }
                editor.trainCode = env["RAILTRACE_DEBUG_CODE"] ?? "S5412"
                editor.fromQuery = env["RAILTRACE_DEBUG_FROM"] ?? "开阳"
                editor.fromQueryChanged()
                editor.toQuery = env["RAILTRACE_DEBUG_TO"] ?? "花溪大学城"
                editor.toQueryChanged()
                editor.refreshPreview()
                Task {
                    await editor.fetchRoute()
                    editor.save()
                }
            default:
                break
            }
        }
    }

    /// 自检：往事件队列里合成鼠标点击，验证「单击选中」与「双击编辑」。
    /// 辅助功能权限被拒时唯一能自动跑通点击路径的办法。
    private func debugClickTest() {
        guard let window, let host = window.contentView else { return }
        guard let table = Self.findTable(in: host) else {
            NSLog("DBG click 找不到 NSTableView")
            return
        }
        NSLog("DBG click table=%@ rows=%d", String(describing: type(of: table)), table.numberOfRows)
        guard table.numberOfRows >= 3 else { return }

        func windowPoint(row: Int) -> NSPoint {
            let rect = table.rect(ofRow: row)
            return table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        }
        func post(_ point: NSPoint, clicks: Int) {
            let stamp = ProcessInfo.processInfo.systemUptime
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: stamp,
                    windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: clicks, pressure: 1
                ) else { continue }
                NSApp.postEvent(event, atStart: false)
            }
        }

        let trips = model.filteredTrips
        let singleAt = windowPoint(row: 1)
        let doubleAt = windowPoint(row: 2)
        // 地图区：内容区右侧 3/4 处，双击不该弹编辑器
        let mapAt = host.convert(
            NSPoint(x: host.bounds.width * 0.75, y: host.bounds.height * 0.5),
            to: nil
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            post(mapAt, clicks: 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            post(mapAt, clicks: 2)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            NSLog("DBG click 地图区双击 editor=%@ → %@",
                  self?.model.editor.map { $0.trainCode } ?? "nil",
                  self?.model.editor == nil ? "PASS" : "FAIL")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            post(singleAt, clicks: 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) { [weak self] in
            guard let self else { return }
            let selected = self.model.selectedTripID
            let expect = trips.count > 1 ? trips[1].id : nil
            NSLog("DBG click 单击后 selected=%@ 期望=%@ → %@",
                  selected?.uuidString ?? "nil", expect?.uuidString ?? "nil",
                  selected == expect ? "PASS" : "FAIL")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            post(doubleAt, clicks: 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.25) {
            post(doubleAt, clicks: 2)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.1) { [weak self] in
            guard let self else { return }
            let expect = trips.count > 2 ? trips[2].trainCode : "nil"
            NSLog("DBG click 双击后 选中=%@ 编辑器=%@ → %@",
                  self.model.selectedTripID?.uuidString ?? "nil",
                  self.model.editor.map { $0.trainCode } ?? "nil",
                  self.model.editor?.trainCode == expect ? "PASS" : "FAIL")
        }
    }

    private static func findTable(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        for sub in view.subviews {
            if let table = findTable(in: sub) { return table }
        }
        return nil
    }

    /// 直连接口自检：查一趟车，把站序打到日志里。
    /// RAILTRACE_DEBUG_FETCH / _FROM / _TO 指定车次与区间。
    private func debugFetch(_ code: String, from fromName: String, to toName: String) async {
        guard let from = RailData.shared.station(named: fromName),
              let to = RailData.shared.station(named: toName)
        else {
            NSLog("DBG fetch 找不到站点：%@ -> %@", fromName, toName)
            return
        }
        do {
            let route = try await Rail12306.shared.fetchRoute(
                trainCode: code, date: Dates.startOfDay(Date()), from: from, to: to
            )
            NSLog("DBG fetch %@ -> %d stops | %@", code, route.stops.count,
                  route.stops.map(\.name).joined(separator: " "))
        } catch {
            NSLog("DBG fetch %@ failed: %@", code, String(describing: error))
        }
    }

    /// 造几条示例行程，配合 RAILTRACE_DEBUG_SEED=1 使用。
    /// 只在测试数据目录里跑（RAILTRACE_DATA_DIR 指向 /tmp），不会碰真实数据。
    private func seedSampleTrips() {
        let samples: [(code: String, from: String, to: String, seat: String, price: Double, daysAgo: Int,
                       coach: String, seatNo: String, depart: String, arrive: String,
                       model: String, position: String)] = [
            ("G805", "北京南", "上海虹桥", "二等座", 553, 412, "08", "12A", "08:00", "12:28", "CR400AF", "靠窗"),
            ("Z501", "北京西", "三亚", "硬卧", 397, 300, "05", "上铺", "20:53", "05:30", "25T", ""),
            ("K105", "北京西", "深圳东", "硬座", 179, 250, "12", "087", "23:56", "11:20", "25G", "过道"),
            ("G3285", "上海虹桥", "成都东", "二等座", 1332, 180, "07", "05F", "07:20", "20:15", "CRH380B", "中间"),
            ("Z111", "哈尔滨西", "海口", "硬卧", 577, 120, "09", "中铺", "20:38", "10:22", "25T", ""),
            ("K385", "沈阳北", "成都龙泉驿", "硬卧", 462, 60, "11", "下铺", "18:06", "21:45", "25G", ""),
            ("G2095", "青岛北", "兰州西", "二等座", 830, 30, "03", "08A", "09:05", "21:37", "CR400AF", "靠窗"),
            // 与 D185 同一天，用来验证「同一天按发车时刻倒序」
            ("G1", "北京南", "上海虹桥", "商务座", 1748, 7, "01", "05A", "14:00", "18:28", "CR400BF", "靠窗"),
            ("D185", "成都东", "西宁", "二等座", 545, 7, "06", "14C", "10:30", "20:12", "CRH5A", "过道"),
        ]
        for s in samples {
            guard let from = RailData.shared.station(named: s.from),
                  let to = RailData.shared.station(named: s.to)
            else { continue }
            let date = Calendar.current.date(byAdding: .day, value: -s.daysAgo, to: Date()) ?? Date()
            model.upsert(Trip(
                date: Dates.startOfDay(date),
                trainCode: s.code,
                trainModel: s.model,
                fromTelecode: from.telecode,
                toTelecode: to.telecode,
                seatClass: s.seat,
                coachNo: s.coach,
                seatNo: s.seatNo,
                seatPosition: s.position.isEmpty ? nil : s.position,
                departTime: s.depart,
                arriveTime: s.arrive,
                ticketPrice: s.price,
                note: ""
            ))
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    // MARK: - 窗口

    private func makeWindow() {
        let root = RootView(model: model)
        let hosting = NSHostingView(rootView: root)

        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        w.title = "RailTrace"
        w.contentView = hosting
        w.minSize = NSSize(width: 900, height: 600)
        w.setFrameAutosaveName("RailTraceMainWindow")
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w

        // SwiftUI 宿主里没有 Settings scene，工具条齿轮走这个闭包
        model.openSettings = { [weak self] in self?.openSettings() }

        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - 设置

    @objc func openSettings() {
        if settingsWindow == nil {
            let hosting = NSHostingView(rootView: SettingsView(model: model, updater: updater))
            let size = hosting.fittingSize
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: size.height),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            w.title = "RailTrace 设置"
            w.contentView = hosting
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: - 更新提示

    private func showUpdatePrompt(_ info: UpdateInfo) {
        if let window = updateWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let root = UpdatePromptView(updater: updater, info: info) { [weak self] in
            self?.updateWindow?.close()
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "软件更新"
        window.contentViewController = NSHostingController(rootView: root)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        updateWindow = window
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === updateWindow { updateWindow = nil }
        if window === settingsWindow { settingsWindow = nil }
    }

    // MARK: - 菜单

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        let about = NSMenuItem(title: "关于 RailTrace", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        appMenu.addItem(about)
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 RailTrace", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 RailTrace", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "文件")
        let newTrip = NSMenuItem(title: "新增行程", action: #selector(addTrip), keyEquivalent: "n")
        newTrip.target = self
        fileMenu.addItem(newTrip)
        fileMenu.addItem(.separator())
        let openData = NSMenuItem(title: "在访达中显示数据文件夹", action: #selector(openDataFolder), keyEquivalent: "")
        openData.target = self
        fileMenu.addItem(openData)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu

        // 缺了这一段，文本框里的 ⌘C / ⌘V 会失效
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "显示")
        let mapTab = NSMenuItem(title: "行程图", action: #selector(showMap), keyEquivalent: "1")
        mapTab.target = self
        viewMenu.addItem(mapTab)
        let statsTab = NSMenuItem(title: "统计", action: #selector(showStats), keyEquivalent: "2")
        statsTab.target = self
        viewMenu.addItem(statsTab)
        viewMenu.addItem(.separator())
        let labels = NSMenuItem(title: "显示站名", action: #selector(toggleLabels), keyEquivalent: "l")
        labels.target = self
        viewMenu.addItem(labels)
        viewItem.submenu = viewMenu

        let winItem = NSMenuItem()
        mainMenu.addItem(winItem)
        let winMenu = NSMenu(title: "窗口")
        winMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        winItem.submenu = winMenu
        NSApp.windowsMenu = winMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func addTrip() {
        model.newTrip()
    }

    @objc private func showMap() {
        model.mainTab = .map
    }

    @objc private func showStats() {
        model.mainTab = .stats
    }

    @objc private func toggleLabels() {
        model.showStationLabels.toggle()
    }

    @objc private func openDataFolder() {
        Storage.ensureDirectory()
        NSWorkspace.shared.open(Storage.rootDirectory)
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "RailTrace",
            .applicationVersion: AppVersion.current,
            .version: AppVersion.current,
            .credits: NSAttributedString(
                string: "铁路旅行路线记录\n车站数据来自 12306，坐标为 GCJ-02。\n数据存在本机，不会上传。",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11),
                    .foregroundColor: NSColor.secondaryLabelColor
                ])
        ])
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
