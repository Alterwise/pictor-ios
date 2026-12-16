import Foundation

/// 保存的文件名：「Pictor 2026-12-13 19.30.12.png」，同一秒重名时加「 (2)」「 (3)」。
public enum FileNamer {
    public static func name(for date: Date, extension ext: String, timeZone: TimeZone = .current,
                            existing: Set<String>) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let stem = String(format: "Pictor %04d-%02d-%02d %02d.%02d.%02d",
                          c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
        var candidate = "\(stem).\(ext)"
        var number = 2
        while existing.contains(candidate) {
            candidate = "\(stem) (\(number)).\(ext)"
            number += 1
        }
        return candidate
    }
}
