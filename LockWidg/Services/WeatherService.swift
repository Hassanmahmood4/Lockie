import Foundation
import Observation
import OSLog

@MainActor
protocol WeatherServicing: AnyObject, Observable {
    /// Nil when no city is set, or when weather is unavailable. Views then
    /// hide weather without an error.
    var report: WeatherReport? { get }

    func beginObserving()
    func endObserving()
    /// Nil when the search could not reach the server.
    func search(_ query: String) async -> [WeatherLocation]?
    /// Fetches now if the city or unit changed, or the report is due.
    func refreshIfNeeded() async
}

/// Weather from Open-Meteo, which needs no key. Refreshes at most every 30
/// minutes, only while a view shows it, and keeps the last result on disk.
@MainActor
@Observable
final class WeatherService: WeatherServicing {
    static let refreshInterval: TimeInterval = 30 * 60
    /// An older cached report is hidden rather than shown as current.
    static let maxAge: TimeInterval = 3 * 60 * 60

    private(set) var report: WeatherReport?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let cacheURL: URL
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var observerCount = 0
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var isFetching = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "Weather")

    init(
        settings: AppSettings,
        session: URLSession = .shared,
        cacheURL: URL = URL.cachesDirectory.appending(path: "io.github.hassanmahmood4.lockwidg/weather.json"),
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.settings = settings
        self.session = session
        self.cacheURL = cacheURL
        self.now = now
        report = Self.loadCache(from: cacheURL)
        report = usable(report)
    }

    // MARK: Observing

    func beginObserving() {
        observerCount += 1
        guard observerCount == 1 else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshIfNeeded()
                let delay = self?.nextDelay ?? Self.refreshInterval
                try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(delay / 10))
            }
        }
    }

    func endObserving() {
        observerCount = max(0, observerCount - 1)
        guard observerCount == 0 else { return }
        refreshTask?.cancel()
        refreshTask = nil
    }

    // MARK: Refresh

    /// 30 minutes normally; after failures 1, 2, 4… minutes, up to 30.
    var nextDelay: TimeInterval {
        guard failures > 0 else { return Self.refreshInterval }
        return min(60 * pow(2, Double(failures - 1)), Self.refreshInterval)
    }

    func refreshIfNeeded() async {
        guard let location = settings.weatherLocation else {
            report = nil
            return
        }
        let unit = settings.temperatureUnit
        if let report, report.locationID == location.id, report.unit == unit,
           now().timeIntervalSince(report.fetchedAt) < Self.refreshInterval {
            return
        }
        guard !isFetching else { return }
        isFetching = true
        defer { isFetching = false }

        do {
            let fresh = try await fetch(location: location, unit: unit)
            // The city or unit may have changed while fetching.
            guard settings.weatherLocation?.id == location.id, settings.temperatureUnit == unit else { return }
            report = fresh
            failures = 0
            saveCache(fresh)
        } catch {
            failures += 1
            logger.info("Weather fetch failed: \(error.localizedDescription, privacy: .public)")
            // Keep a recent report for the same place; otherwise hide weather.
            if let report, report.locationID != location.id || report.unit != unit {
                self.report = nil
            }
            report = usable(report)
        }
    }

    private func usable(_ report: WeatherReport?) -> WeatherReport? {
        guard let report,
              let location = settings.weatherLocation,
              report.locationID == location.id,
              now().timeIntervalSince(report.fetchedAt) < Self.maxAge
        else { return nil }
        return report
    }

    private func fetch(location: WeatherLocation, unit: TemperatureUnit) async throws -> WeatherReport {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", location.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", location.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "temperature_unit", value: unit.rawValue),
        ]
        let response: ForecastResponse = try await get(components.url!)
        return WeatherReport(
            temperature: response.current.temperature_2m,
            high: response.daily.temperature_2m_max.first.flatMap { $0 } ?? response.current.temperature_2m,
            low: response.daily.temperature_2m_min.first.flatMap { $0 } ?? response.current.temperature_2m,
            code: response.current.weather_code,
            isDay: response.current.is_day == 1,
            fetchedAt: now(),
            locationID: location.id,
            unit: unit
        )
    }

    // MARK: City search

    func search(_ query: String) async -> [WeatherLocation]? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: "8"),
            URLQueryItem(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en"),
            URLQueryItem(name: "format", value: "json"),
        ]
        do {
            let response: GeocodingResponse = try await get(components.url!)
            return (response.results ?? []).map {
                WeatherLocation(
                    name: $0.name,
                    region: $0.admin1 ?? "",
                    country: $0.country ?? "",
                    latitude: $0.latitude,
                    longitude: $0.longitude
                )
            }
        } catch {
            logger.info("City search failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: Network and cache

    private func get<T: Decodable & Sendable>(_ url: URL) async throws -> T {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func saveCache(_ report: WeatherReport) {
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(report) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    private static func loadCache(from url: URL) -> WeatherReport? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(WeatherReport.self, from: $0) }
    }
}

#if DEBUG
@MainActor
@Observable
final class FakeWeatherService: WeatherServicing {
    var report: WeatherReport? = WeatherReport(
        temperature: 12, high: 15, low: 6, code: 2, isDay: true,
        fetchedAt: .now, locationID: "preview", unit: .celsius
    )
    func beginObserving() {}
    func endObserving() {}
    func search(_ query: String) async -> [WeatherLocation]? { [] }
    func refreshIfNeeded() async {}
}
#endif
