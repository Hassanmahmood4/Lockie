import Foundation

enum TemperatureUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case celsius
    case fahrenheit

    var id: String { rawValue }
    var title: String { self == .celsius ? "Celsius" : "Fahrenheit" }
}

/// A place the user picked from the city search.
struct WeatherLocation: Codable, Hashable, Identifiable, Sendable {
    var name: String
    var region: String
    var country: String
    var latitude: Double
    var longitude: Double

    var id: String { "\(latitude),\(longitude)" }

    /// "Lahore, Punjab, Pakistan"
    var displayName: String {
        [name, region, country].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

struct WeatherReport: Codable, Equatable, Sendable {
    var temperature: Double
    var high: Double
    var low: Double
    var code: Int
    var isDay: Bool
    var fetchedAt: Date
    var locationID: String
    var unit: TemperatureUnit

    var condition: WeatherCondition { WeatherCondition(code: code, isDay: isDay) }
}

/// WMO weather codes, as Open-Meteo reports them.
struct WeatherCondition: Equatable, Sendable {
    let symbol: String
    let title: String

    init(code: Int, isDay: Bool) {
        switch code {
        case 0:
            (symbol, title) = (isDay ? "sun.max.fill" : "moon.stars.fill", "Clear")
        case 1:
            (symbol, title) = (isDay ? "sun.max.fill" : "moon.fill", "Mostly Clear")
        case 2:
            (symbol, title) = (isDay ? "cloud.sun.fill" : "cloud.moon.fill", "Partly Cloudy")
        case 3:
            (symbol, title) = ("cloud.fill", "Cloudy")
        case 45, 48:
            (symbol, title) = ("cloud.fog.fill", "Fog")
        case 51, 53, 55:
            (symbol, title) = ("cloud.drizzle.fill", "Drizzle")
        case 56, 57:
            (symbol, title) = ("cloud.sleet.fill", "Freezing Drizzle")
        case 61, 63:
            (symbol, title) = ("cloud.rain.fill", "Rain")
        case 65:
            (symbol, title) = ("cloud.heavyrain.fill", "Heavy Rain")
        case 66, 67:
            (symbol, title) = ("cloud.sleet.fill", "Freezing Rain")
        case 71, 73, 77:
            (symbol, title) = ("cloud.snow.fill", "Snow")
        case 75:
            (symbol, title) = ("cloud.snow.fill", "Heavy Snow")
        case 80, 81:
            (symbol, title) = (isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill", "Showers")
        case 82:
            (symbol, title) = ("cloud.heavyrain.fill", "Heavy Showers")
        case 85, 86:
            (symbol, title) = ("cloud.snow.fill", "Snow Showers")
        case 95:
            (symbol, title) = ("cloud.bolt.fill", "Thunderstorm")
        case 96, 99:
            (symbol, title) = ("cloud.bolt.rain.fill", "Thunderstorm")
        default:
            (symbol, title) = ("cloud.fill", "Cloudy")
        }
    }
}

// MARK: Open-Meteo responses

struct ForecastResponse: Decodable, Sendable {
    struct Current: Decodable, Sendable {
        let temperature_2m: Double
        let weather_code: Int
        let is_day: Int
    }

    struct Daily: Decodable, Sendable {
        let temperature_2m_max: [Double?]
        let temperature_2m_min: [Double?]
    }

    let current: Current
    let daily: Daily
}

struct GeocodingResponse: Decodable, Sendable {
    struct Result: Decodable, Sendable {
        let name: String
        let latitude: Double
        let longitude: Double
        let country: String?
        let admin1: String?
    }

    /// Missing when nothing matches.
    let results: [Result]?
}
