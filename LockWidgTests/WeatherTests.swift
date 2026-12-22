import Foundation
import Testing
@testable import LockWidg

/// Answers requests from a table instead of the network.
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var responses: [String: (status: Int, body: Data)] = [:]
    nonisolated(unsafe) static var requestCount = 0

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requestCount += 1
        let host = request.url?.host ?? ""
        guard let stub = Self.responses[host] else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
@Suite(.serialized)
struct WeatherServiceTests {
    static let forecast = Data("""
    {"current":{"time":"2026-12-22T15:15","interval":900,"temperature_2m":7.5,"weather_code":0,"is_day":1},
     "daily":{"time":["2026-12-22"],"temperature_2m_max":[7.8],"temperature_2m_min":[4.7]}}
    """.utf8)

    static let geocoding = Data("""
    {"results":[{"id":2643743,"name":"London","latitude":51.50853,"longitude":-0.12574,
      "country":"United Kingdom","admin1":"England"},
     {"id":6058560,"name":"London","latitude":42.98339,"longitude":-81.23304,"country":"Canada"}],
     "generationtime_ms":0.5}
    """.utf8)

    static let london = WeatherLocation(name: "London", region: "England", country: "United Kingdom", latitude: 51.50853, longitude: -0.12574)

    final class Clock {
        var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    }

    private func makeService(clock: Clock, location: WeatherLocation? = london) -> (WeatherService, AppSettings) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "WeatherTests-\(UUID().uuidString)")!)
        settings.weatherLocation = location
        settings.temperatureUnit = .celsius
        let cache = FileManager.default.temporaryDirectory.appending(path: "weather-\(UUID().uuidString).json")
        let service = WeatherService(settings: settings, session: StubURLProtocol.session(), cacheURL: cache) { clock.now }
        return (service, settings)
    }

    @Test func fetchesAndDecodes() async {
        StubURLProtocol.responses = ["api.open-meteo.com": (200, Self.forecast)]
        let clock = Clock()
        let (service, _) = makeService(clock: clock)
        await service.refreshIfNeeded()

        let report = service.report
        #expect(report?.temperature == 7.5)
        #expect(report?.high == 7.8)
        #expect(report?.low == 4.7)
        #expect(report?.condition.title == "Clear")
        #expect(report?.condition.symbol == "sun.max.fill")
    }

    @Test func refreshesAtMostEvery30Minutes() async {
        StubURLProtocol.responses = ["api.open-meteo.com": (200, Self.forecast)]
        StubURLProtocol.requestCount = 0
        let clock = Clock()
        let (service, _) = makeService(clock: clock)

        await service.refreshIfNeeded()
        clock.now += 10 * 60
        await service.refreshIfNeeded()
        #expect(StubURLProtocol.requestCount == 1)

        clock.now += 25 * 60
        await service.refreshIfNeeded()
        #expect(StubURLProtocol.requestCount == 2)
    }

    @Test func refetchesWhenUnitChanges() async {
        StubURLProtocol.responses = ["api.open-meteo.com": (200, Self.forecast)]
        StubURLProtocol.requestCount = 0
        let clock = Clock()
        let (service, settings) = makeService(clock: clock)

        await service.refreshIfNeeded()
        settings.temperatureUnit = .fahrenheit
        await service.refreshIfNeeded()
        #expect(StubURLProtocol.requestCount == 2)
        #expect(service.report?.unit == .fahrenheit)
    }

    @Test func offlineKeepsRecentReport() async {
        StubURLProtocol.responses = ["api.open-meteo.com": (200, Self.forecast)]
        let clock = Clock()
        let (service, _) = makeService(clock: clock)
        await service.refreshIfNeeded()

        StubURLProtocol.responses = [:]
        clock.now += 40 * 60
        await service.refreshIfNeeded()
        #expect(service.report?.temperature == 7.5)
    }

    @Test func offlineHidesOldReport() async {
        StubURLProtocol.responses = ["api.open-meteo.com": (200, Self.forecast)]
        let clock = Clock()
        let (service, _) = makeService(clock: clock)
        await service.refreshIfNeeded()

        StubURLProtocol.responses = [:]
        clock.now += 4 * 60 * 60
        await service.refreshIfNeeded()
        #expect(service.report == nil)
    }

    @Test func retriesSoonerAfterFailures() async {
        StubURLProtocol.responses = [:]
        let clock = Clock()
        let (service, _) = makeService(clock: clock)
        #expect(service.nextDelay == 30 * 60)
        await service.refreshIfNeeded()
        #expect(service.nextDelay == 60)
        await service.refreshIfNeeded()
        #expect(service.nextDelay == 120)
        StubURLProtocol.responses = ["api.open-meteo.com": (200, Self.forecast)]
        await service.refreshIfNeeded()
        #expect(service.nextDelay == 30 * 60)
    }

    @Test func serverErrorHidesWeatherForNewCity() async {
        StubURLProtocol.responses = ["api.open-meteo.com": (500, Data())]
        let clock = Clock()
        let (service, _) = makeService(clock: clock)
        await service.refreshIfNeeded()
        #expect(service.report == nil)
    }

    @Test func noCityMeansNoWeather() async {
        StubURLProtocol.responses = ["api.open-meteo.com": (200, Self.forecast)]
        let clock = Clock()
        let (service, _) = makeService(clock: clock, location: nil)
        await service.refreshIfNeeded()
        #expect(service.report == nil)
    }

    @Test func searchReturnsCities() async {
        StubURLProtocol.responses = ["geocoding-api.open-meteo.com": (200, Self.geocoding)]
        let clock = Clock()
        let (service, _) = makeService(clock: clock)
        let results = await service.search("London") ?? []
        #expect(results.count == 2)
        #expect(results.first?.displayName == "London, England, United Kingdom")
        #expect(results.last?.displayName == "London, Canada")
    }

    @Test func searchWithNoMatchesOrNoNetwork() async {
        StubURLProtocol.responses = ["geocoding-api.open-meteo.com": (200, Data(#"{"generationtime_ms":0.3}"#.utf8))]
        let clock = Clock()
        let (service, _) = makeService(clock: clock)
        #expect(await service.search("Xqzzy") == [])
        StubURLProtocol.responses = [:]
        #expect(await service.search("London") == nil)
        #expect(await service.search("L") == [])
    }
}

@MainActor
struct WeatherConditionTests {
    @Test func mapsCodes() {
        #expect(WeatherCondition(code: 0, isDay: false).symbol == "moon.stars.fill")
        #expect(WeatherCondition(code: 3, isDay: true).title == "Cloudy")
        #expect(WeatherCondition(code: 63, isDay: true).symbol == "cloud.rain.fill")
        #expect(WeatherCondition(code: 75, isDay: true).title == "Heavy Snow")
        #expect(WeatherCondition(code: 99, isDay: true).symbol == "cloud.bolt.rain.fill")
        #expect(WeatherCondition(code: 1234, isDay: true).title == "Cloudy")
    }

    @Test func roundsDegrees() {
        #expect(WeatherSummary.degrees(7.5) == "8°")
        #expect(WeatherSummary.degrees(-0.4) == "0°")
    }
}
