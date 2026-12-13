import Foundation

/// Open-Meteo /v1/forecast response (verified live Dec 2026, timezone=auto, wind_speed_unit=kn).
public struct OpenMeteoResponse: Decodable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let utc_offset_seconds: Int
    public let timezone: String
    public let elevation: Double?
    public let current: Current?
    public let hourly: Hourly?
    public let daily: Daily?

    public struct Current: Decodable, Sendable {
        public let time: String
        public let temperature_2m: Double?
        public let relative_humidity_2m: Double?
        public let apparent_temperature: Double?
        public let is_day: Int?
        public let precipitation: Double?
        public let weather_code: Int?
        public let cloud_cover: Double?
        public let pressure_msl: Double?
        public let wind_speed_10m: Double?
        public let wind_direction_10m: Double?
        public let wind_gusts_10m: Double?
        public let visibility: Double?
    }

    public struct Hourly: Decodable, Sendable {
        public let time: [String]
        public let temperature_2m: [Double?]?
        public let precipitation_probability: [Double?]?
        public let precipitation: [Double?]?
        public let weather_code: [Int?]?
        public let cloud_cover: [Double?]?
        public let cloud_cover_low: [Double?]?
        public let cloud_cover_mid: [Double?]?
        public let cloud_cover_high: [Double?]?
        public let visibility: [Double?]?
        public let wind_speed_10m: [Double?]?
        public let wind_direction_10m: [Double?]?
        public let wind_gusts_10m: [Double?]?
        public let is_day: [Int?]?
        public let wind_speed_850hPa: [Double?]?
        public let wind_direction_850hPa: [Double?]?
    }

    public struct Daily: Decodable, Sendable {
        public let time: [String]
        public let weather_code: [Int?]?
        public let temperature_2m_max: [Double?]?
        public let temperature_2m_min: [Double?]?
        public let sunrise: [String?]?
        public let sunset: [String?]?
        public let precipitation_sum: [Double?]?
        public let precipitation_probability_max: [Double?]?
        public let wind_speed_10m_max: [Double?]?
        public let wind_direction_10m_dominant: [Double?]?
        public let uv_index_max: [Double?]?
    }

    public static func url(latitude: Double, longitude: Double) -> URL {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", latitude)),
            .init(name: "longitude", value: String(format: "%.4f", longitude)),
            .init(name: "current", value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,cloud_cover,pressure_msl,wind_speed_10m,wind_direction_10m,wind_gusts_10m,visibility"),
            .init(name: "hourly", value: "temperature_2m,precipitation_probability,precipitation,weather_code,cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,visibility,wind_speed_10m,wind_direction_10m,wind_gusts_10m,is_day,wind_speed_850hPa,wind_direction_850hPa"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_sum,precipitation_probability_max,wind_speed_10m_max,wind_direction_10m_dominant,uv_index_max"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "10"),
            .init(name: "wind_speed_unit", value: "kn"),
        ]
        return c.url!
    }
}

public struct CurrentWeather: Hashable, Sendable {
    public var time: Date
    public var temperatureC: Double?
    public var apparentC: Double?
    public var humidity: Double?
    public var isDay: Bool
    public var condition: WeatherCondition
    public var cloudCover: Double?
    public var pressureHPa: Double?
    public var windKt: Double?
    public var windDirDeg: Double?
    public var gustKt: Double?
    public var visibilityM: Double?
    public var precipitationMM: Double?
}

public struct HourlyWeather: Hashable, Sendable, Identifiable {
    public var id: Date { time }
    public var time: Date
    public var temperatureC: Double?
    public var precipProbability: Double?
    public var precipitationMM: Double?
    public var condition: WeatherCondition
    public var isDay: Bool
    public var cloudLow: Double?
    public var cloudMid: Double?
    public var cloudHigh: Double?
    public var cloudTotal: Double?
    public var visibilityM: Double?
    public var windKt: Double?
    public var windDirDeg: Double?
    public var gustKt: Double?
    public var wind850Kt: Double?
    public var wind850DirDeg: Double?
}

public struct DailyWeather: Hashable, Sendable, Identifiable {
    public var id: Date { date }
    public var date: Date
    public var condition: WeatherCondition
    public var maxC: Double?
    public var minC: Double?
    public var sunrise: Date?
    public var sunset: Date?
    public var precipitationMM: Double?
    public var precipProbability: Double?
    public var windMaxKt: Double?
    public var windDirDeg: Double?
    public var uvIndex: Double?
}

public struct WeatherForecast: Hashable, Sendable {
    public var location: GeoPoint
    public var timeZone: TimeZone
    public var current: CurrentWeather?
    public var hourly: [HourlyWeather]
    public var daily: [DailyWeather]

    /// Hourly entries from the current hour onward.
    public func upcomingHours(from now: Date = Date(), count: Int = 24) -> [HourlyWeather] {
        let start = now.addingTimeInterval(-3600)
        return Array(hourly.filter { $0.time > start }.prefix(count))
    }
}

extension OpenMeteoResponse {
    public func toForecast() -> WeatherForecast {
        let tz = TimeZone(identifier: timezone) ?? TimeZone(secondsFromGMT: utc_offset_seconds) ?? .current
        let dt = OpenMeteoResponse.formatter("yyyy-MM-dd'T'HH:mm", tz)
        let d = OpenMeteoResponse.formatter("yyyy-MM-dd", tz)
        func at<T>(_ a: [T?]?, _ i: Int) -> T? { guard let a, i < a.count else { return nil }; return a[i] }

        var cur: CurrentWeather?
        if let c = current, let time = dt.date(from: c.time) {
            cur = CurrentWeather(time: time, temperatureC: c.temperature_2m, apparentC: c.apparent_temperature,
                                 humidity: c.relative_humidity_2m, isDay: (c.is_day ?? 1) == 1,
                                 condition: WeatherCondition(wmo: c.weather_code ?? 0), cloudCover: c.cloud_cover,
                                 pressureHPa: c.pressure_msl, windKt: c.wind_speed_10m, windDirDeg: c.wind_direction_10m,
                                 gustKt: c.wind_gusts_10m, visibilityM: c.visibility, precipitationMM: c.precipitation)
        }
        var hours: [HourlyWeather] = []
        if let h = hourly {
            for (i, ts) in h.time.enumerated() {
                guard let time = dt.date(from: ts) else { continue }
                hours.append(HourlyWeather(time: time, temperatureC: at(h.temperature_2m, i),
                                           precipProbability: at(h.precipitation_probability, i),
                                           precipitationMM: at(h.precipitation, i),
                                           condition: WeatherCondition(wmo: at(h.weather_code, i) ?? 0),
                                           isDay: (at(h.is_day, i) ?? 1) == 1,
                                           cloudLow: at(h.cloud_cover_low, i), cloudMid: at(h.cloud_cover_mid, i),
                                           cloudHigh: at(h.cloud_cover_high, i), cloudTotal: at(h.cloud_cover, i),
                                           visibilityM: at(h.visibility, i), windKt: at(h.wind_speed_10m, i),
                                           windDirDeg: at(h.wind_direction_10m, i), gustKt: at(h.wind_gusts_10m, i),
                                           wind850Kt: at(h.wind_speed_850hPa, i), wind850DirDeg: at(h.wind_direction_850hPa, i)))
            }
        }
        var days: [DailyWeather] = []
        if let dd = daily {
            for (i, ts) in dd.time.enumerated() {
                guard let date = d.date(from: ts) else { continue }
                days.append(DailyWeather(date: date, condition: WeatherCondition(wmo: at(dd.weather_code, i) ?? 0),
                                         maxC: at(dd.temperature_2m_max, i), minC: at(dd.temperature_2m_min, i),
                                         sunrise: at(dd.sunrise, i).flatMap { dt.date(from: $0) },
                                         sunset: at(dd.sunset, i).flatMap { dt.date(from: $0) },
                                         precipitationMM: at(dd.precipitation_sum, i),
                                         precipProbability: at(dd.precipitation_probability_max, i),
                                         windMaxKt: at(dd.wind_speed_10m_max, i), windDirDeg: at(dd.wind_direction_10m_dominant, i),
                                         uvIndex: at(dd.uv_index_max, i)))
            }
        }
        return WeatherForecast(location: GeoPoint(latitude: latitude, longitude: longitude), timeZone: tz,
                               current: cur, hourly: hours, daily: days)
    }

    static func formatter(_ format: String, _ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = tz
        f.dateFormat = format
        return f
    }
}

/// WMO weather interpretation codes used by Open-Meteo.
public enum WeatherCondition: String, Hashable, Sendable, CaseIterable {
    case clear, mainlyClear, partlyCloudy, overcast, fog, drizzle, freezingDrizzle, rain, freezingRain,
         snow, rainShowers, snowShowers, thunderstorm, hail

    public init(wmo: Int) {
        switch wmo {
        case 0: self = .clear
        case 1: self = .mainlyClear
        case 2: self = .partlyCloudy
        case 3: self = .overcast
        case 45, 48: self = .fog
        case 51, 53, 55: self = .drizzle
        case 56, 57: self = .freezingDrizzle
        case 61, 63, 65: self = .rain
        case 66, 67: self = .freezingRain
        case 71, 73, 75, 77: self = .snow
        case 80, 81, 82: self = .rainShowers
        case 85, 86: self = .snowShowers
        case 95: self = .thunderstorm
        case 96, 99: self = .hail
        default: self = .partlyCloudy
        }
    }

    public var description: String {
        switch self {
        case .clear: return "Clear"
        case .mainlyClear: return "Mainly clear"
        case .partlyCloudy: return "Partly cloudy"
        case .overcast: return "Overcast"
        case .fog: return "Fog"
        case .drizzle: return "Drizzle"
        case .freezingDrizzle: return "Freezing drizzle"
        case .rain: return "Rain"
        case .freezingRain: return "Freezing rain"
        case .snow: return "Snow"
        case .rainShowers: return "Showers"
        case .snowShowers: return "Snow showers"
        case .thunderstorm: return "Thunderstorm"
        case .hail: return "Thunderstorm with hail"
        }
    }

    public func symbolName(isDay: Bool) -> String {
        switch self {
        case .clear: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case .mainlyClear: return isDay ? "sun.min.fill" : "moon.fill"
        case .partlyCloudy: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .overcast: return "cloud.fill"
        case .fog: return "cloud.fog.fill"
        case .drizzle, .freezingDrizzle: return "cloud.drizzle.fill"
        case .rain, .freezingRain: return "cloud.rain.fill"
        case .snow, .snowShowers: return "cloud.snow.fill"
        case .rainShowers: return isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case .thunderstorm: return "cloud.bolt.rain.fill"
        case .hail: return "cloud.hail.fill"
        }
    }

    /// Broad family used to pick the animated background palette.
    public var family: Family {
        switch self {
        case .clear, .mainlyClear: return .clear
        case .partlyCloudy: return .cloudy
        case .overcast, .fog: return .overcast
        case .drizzle, .freezingDrizzle, .rain, .freezingRain, .rainShowers: return .rain
        case .snow, .snowShowers: return .snow
        case .thunderstorm, .hail: return .storm
        }
    }

    public enum Family: String, Sendable { case clear, cloudy, overcast, rain, snow, storm }
}
