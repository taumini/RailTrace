import Foundation

enum Dates {

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "zh_CN")
        c.timeZone = TimeZone.current
        return c
    }()

    static func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    /// DateFormatter 创建很贵，列表每行、统计、12306 查询都要用，缓存起来。
    private static let dayFormatter: DateFormatter = makeFormatter("yyyy-MM-dd")
    private static let monthDayFormatter: DateFormatter = makeFormatter("MM-dd")

    private static func makeFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f
    }

    /// yyyy-MM-dd
    static func dayString(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    static func year(_ date: Date) -> Int {
        calendar.component(.year, from: date)
    }

    static func monthDay(_ date: Date) -> String {
        monthDayFormatter.string(from: date)
    }
}

/// 时刻文本（HH:mm）。车票上的时刻是手打的，格式很随意，统一清洗。
enum Times {

    /// 把「835」「8:35」「08：35」「08:35」都洗成「08:35」。洗不出来返回 nil。
    static func normalize(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let digits = t.filter { $0.isNumber }
        guard digits.count == 3 || digits.count == 4,
              let value = Int(digits) else { return nil }
        let hour = value / 100
        let minute = value % 100
        guard hour < 24, minute < 60 else { return nil }
        return String(format: "%02d:%02d", hour, minute)
    }

    /// 两个 HH:mm 之间的时长，如「4 小时 28 分」。
    /// arriveDayOffset 是站序给出的到站跨天偏移（0=当天，1=次日，2=第三天…）。
    static func duration(from: String?, to: String?, arriveDayOffset: Int = 0) -> String? {
        guard let gap = gapMinutes(from: from, to: to, arriveDayOffset: arriveDayOffset) else { return nil }
        let h = gap / 60
        let m = gap % 60
        if h == 0 { return "\(m) 分" }
        if m == 0 { return "\(h) 小时" }
        return "\(h) 小时 \(m) 分"
    }

    /// 两个 HH:mm 之间相差多少分钟。算不出来返回 nil。
    /// 已知到站跨了几天就按它算（能区分 02:00→03:00 是 1 小时还是 25 小时）；
    /// 未知（没有站序）时退回「到站时刻更早就算次日」。
    static func gapMinutes(from: String?, to: String?, arriveDayOffset: Int = 0) -> Int? {
        guard let a = minutes(from: from), let b = minutes(from: to) else { return nil }
        var gap = b - a + arriveDayOffset * 24 * 60
        if gap < 0 { gap += 24 * 60 }
        return gap > 0 ? gap : nil
    }

    /// HH:mm 转成距零点的分钟数，用于排序。
    static func minutes(from text: String?) -> Int? {
        guard let text, let normalized = normalize(text) else { return nil }
        let parts = normalized.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }
}
