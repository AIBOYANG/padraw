import os

public nonisolated enum PadrawLog {
    public static let subsystem = "com.yangyuxuan.padraw"

    public static let session = Logger(subsystem: subsystem, category: "session")
    public static let continuity = Logger(subsystem: subsystem, category: "continuity")
    public static let systemIO = Logger(subsystem: subsystem, category: "systemIO")
    public static let wheel = Logger(subsystem: subsystem, category: "wheel")
    public static let stage = Logger(subsystem: subsystem, category: "stage")
    public static let settings = Logger(subsystem: subsystem, category: "settings")
    public static let image = Logger(subsystem: subsystem, category: "image")
}
