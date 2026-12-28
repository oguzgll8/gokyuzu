// Gökyüzü — current clouds / rain / fog from Open-Meteo (free, no API key). Opt-in; off by default.

import Foundation
import Network

final class WeatherService: ObservableObject {
    enum Failure {
        case offline, timeout, server, unreadable

        var text: String {
            switch self {
            case .offline: return L("İnternet bağlantısı yok", "No internet connection")
            case .timeout: return L("Hava servisi yanıt vermedi", "The weather service did not respond")
            case .server: return L("Hava servisi şu an çalışmıyor", "The weather service is not available right now")
            case .unreadable: return L("Hava verisi okunamadı", "The weather data could not be read")
            }
        }
    }

    @Published private(set) var current: WeatherInfo?
    /// Time of the last good answer for this place; stays set after the data itself expires.
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var failure: Failure?
    /// Why the last attempt failed (nil after a success, and while weather is off).
    var lastError: String? { failure?.text }

    /// Called on the main thread whenever `current` or `failure` changes.
    var onChange: (() -> Void)?

    private let session: URLSession
    private let retryDelays: [TimeInterval]
    private let maxAge: TimeInterval
    private var location: GeoLocation?
    private var task: URLSessionDataTask?
    private var fetchID = 0
    private var failures = 0
    private var nextFetch: Timer?
    private var expiry: Timer?
    private var pathMonitor: NWPathMonitor?
    private var wasOnline = true

    static let refreshInterval: TimeInterval = 20 * 60

    private(set) var isRunning = false

    /// Data older than `maxAge` is ignored (clear sky) so a stale storm never sticks on screen.
    init(session: URLSession = WeatherService.makeSession(),
         retryDelays: [TimeInterval] = [30, 60, 120, 300, 600], maxAge: TimeInterval = 3 * 3600) {
        self.session = session
        self.retryDelays = retryDelays
        self.maxAge = maxAge
    }

    private static func makeSession() -> URLSession {
        let c = URLSessionConfiguration.ephemeral   // no cookies or cache on disk
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 30
        c.urlCache = nil
        return URLSession(configuration: c)
    }

    func start(location: GeoLocation) {
        self.location = location
        isRunning = true
        watchNetwork()
        fetch()
    }

    func stop() {
        isRunning = false
        cancelRequest()
        pathMonitor?.cancel()
        pathMonitor = nil
        clearData()
        onChange?()
    }

    func locationChanged(_ loc: GeoLocation) {
        guard isRunning, loc != location else { return }
        let samePlace = location.map { Self.query($0) == Self.query(loc) } ?? false
        location = loc
        if samePlace { return }     // the request would be identical
        clearData()
        onChange?()
        fetch()
    }

    /// After sleep: refresh unless the data is still recent.
    func wake() {
        guard isRunning else { return }
        failures = 0
        expireIfNeeded()
        refreshIfOlder(than: Self.refreshInterval / 2)
    }

    /// Weather to draw now (nil when off, missing or too old).
    var usable: WeatherInfo? {
        guard let w = current, abs(Date().timeIntervalSince(w.fetchedAt)) < maxAge else { return nil }
        return w
    }

    // MARK: Requests

    /// Coordinates rounded to about 1 km; nothing else about the user is in the request.
    private static func query(_ loc: GeoLocation) -> [URLQueryItem] {
        [URLQueryItem(name: "latitude", value: String(format: "%.2f", loc.latitudeDeg)),
         URLQueryItem(name: "longitude", value: String(format: "%.2f", loc.longitudeDeg))]
    }

    private func fetch() {
        guard isRunning, let loc = location else { return }
        cancelRequest()
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = Self.query(loc) + [
            URLQueryItem(name: "current", value: "cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,precipitation,snowfall,weather_code"),
        ]
        guard let url = comps.url else { return }
        let id = fetchID
        task = CappedFetch.start(URLRequest(url: url), in: session) { [weak self] data, response, error in
            let result = Self.result(data: data, response: response, error: error)
            DispatchQueue.main.async {
                // A cancelled request, or one for a place left meanwhile, says nothing about now.
                guard let self, id == self.fetchID else { return }
                self.finish(result)
            }
        }
    }

    private func cancelRequest() {
        fetchID += 1
        task?.cancel()
        task = nil
        nextFetch?.invalidate()
        nextFetch = nil
    }

    private func finish(_ result: Result<WeatherInfo, FetchError>) {
        task = nil
        let delay: TimeInterval
        switch result {
        case .success(let info):
            current = info
            lastUpdated = info.fetchedAt
            failure = nil
            failures = 0
            delay = Self.refreshInterval
            expiry?.invalidate()
            expiry = timer(after: maxAge) { [weak self] in self?.expireIfNeeded() }
        case .failure(let error):
            failure = error.reason
            delay = failures < retryDelays.count ? retryDelays[failures] : Self.refreshInterval
            failures += 1
            expireIfNeeded()
        }
        nextFetch = timer(after: delay) { [weak self] in self?.fetch() }
        onChange?()
    }

    private func refreshIfOlder(than age: TimeInterval) {
        if failure == nil, let t = lastUpdated, abs(Date().timeIntervalSince(t)) < age { return }
        fetch()
    }

    private func expireIfNeeded() {
        guard current != nil, usable == nil else { return }
        current = nil
        onChange?()
    }

    private func clearData() {
        expiry?.invalidate()
        expiry = nil
        current = nil
        lastUpdated = nil
        failure = nil
        failures = 0
    }

    private func timer(after delay: TimeInterval, _ block: @escaping () -> Void) -> Timer {
        let t = Timer(timeInterval: delay, repeats: false) { _ in block() }
        t.tolerance = delay * 0.05
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    /// Fetch as soon as the connection comes back instead of waiting for the next retry.
    private func watchNetwork() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let online = path.status == .satisfied
            if online && !self.wasOnline {
                self.failures = 0
                self.refreshIfOlder(than: Self.refreshInterval)
            }
            self.wasOnline = online
        }
        monitor.start(queue: .main)
        pathMonitor = monitor
    }

    // MARK: Response

    private struct FetchError: Error { let reason: Failure }

    private struct Response: Decodable {
        struct Current: Decodable {
            let interval: Double?
            let cloud_cover: Double
            let cloud_cover_low: Double?
            let cloud_cover_mid: Double?
            let cloud_cover_high: Double?
            let precipitation: Double?
            let snowfall: Double?
            let weather_code: Int?
        }
        let current: Current
    }

    private static func result(data: Data?, response: URLResponse?, error: Error?) -> Result<WeatherInfo, FetchError> {
        if let error {
            switch (error as? URLError)?.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed,
                 .dataNotAllowed, .internationalRoamingOff:
                return .failure(FetchError(reason: .offline))
            case .timedOut:
                return .failure(FetchError(reason: .timeout))
            default:
                return .failure(FetchError(reason: .server))
            }
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return .failure(FetchError(reason: .server)) }
        guard let info = data.flatMap(parse) else { return .failure(FetchError(reason: .unreadable)) }
        return .success(info)
    }

    private static func parse(_ data: Data) -> WeatherInfo? {
        guard let c = try? JSONDecoder().decode(Response.self, from: data).current else { return nil }
        func fraction(_ percent: Double?) -> Double { min(1, max(0, (percent ?? 0) / 100)) }
        let code = c.weather_code ?? 0
        // Open-Meteo gives the sum over the last `interval` seconds (900); WeatherInfo wants mm/h.
        let interval = c.interval.flatMap { $0 > 0 ? $0 : nil } ?? 900
        return WeatherInfo(
            cloudCover: fraction(c.cloud_cover),
            lowCloud: fraction(c.cloud_cover_low),
            midCloud: fraction(c.cloud_cover_mid),
            highCloud: fraction(c.cloud_cover_high),
            precipitation: max(0, c.precipitation ?? 0) * 3600 / interval,
            isSnow: (c.snowfall ?? 0) > 0 || (71...77).contains(code) || (85...86).contains(code),
            fog: code == 45 || code == 48,
            fetchedAt: Date())
    }
}
