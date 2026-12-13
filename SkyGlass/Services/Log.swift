import os

enum Log {
    static let subsystem = "app.skyglass"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let network = Logger(subsystem: subsystem, category: "network")
    static let aircraft = Logger(subsystem: subsystem, category: "aircraft")
    static let weather = Logger(subsystem: subsystem, category: "weather")
    static let notifications = Logger(subsystem: subsystem, category: "notifications")
}
