import Foundation

enum BiliFormat {
    /// 播放量等计数的中文短格式：5474605 → "547.5万"。
    static func count(_ value: Int64) -> String {
        switch value {
        case 100_000_000...:
            return String(format: "%.1f亿", Double(value) / 100_000_000)
        case 10_000...:
            return String(format: "%.1f万", Double(value) / 10_000)
        default:
            return "\(value)"
        }
    }

    /// 字节数 → "12.3MB" / "1.2GB"。
    static func bytes(_ value: Int64) -> String {
        if value >= 1_073_741_824 {
            return String(format: "%.2fGB", Double(value) / 1_073_741_824)
        }
        if value >= 1_048_576 {
            return String(format: "%.1fMB", Double(value) / 1_048_576)
        }
        if value >= 1024 {
            return String(format: "%.0fKB", Double(value) / 1024)
        }
        return "\(value)B"
    }

    /// 整数秒 → "15:52" / "1:02:03"。
    static func duration(seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }
}
