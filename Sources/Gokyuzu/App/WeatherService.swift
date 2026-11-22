// Gökyüzü — current clouds / rain / fog from Open-Meteo (free, no API key). Opt-in; off by default.

import Foundation

final class WeatherService: ObservableObject {
    @Published private(set) var current: WeatherInfo?
    @Published private(set) var lastError: String?

    /// Called on the main thread whenever `current` changes.
    var onChange: (() -> Void)?

    private var timer: Timer?
    private var location: GeoLocation?
    private var task: URLSessionDataTask?
    static let refreshInterval: TimeInterval = 20 * 60
    /// Older data is ignored (clear sky) so a stale storm never sticks on screen.
    static let maxAge: TimeInterval = 3 * 3600

    var isRunning: Bool { timer != nil }

    func start(location: GeoLocation) {
        self.location = location
        fetch()
        guard timer == nil else { return }
        let t = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in self?.fetch() }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        task?.cancel()
        current = nil
        onChange?()
    }

    func locationChanged(_ loc: GeoLocation) {
        guard isRunning, loc != location else { return }
        location = loc
        current = nil
        onChange?()
        fetch()
    }

    /// Weather to draw now (nil when off, missing or too old).
    var usable: WeatherInfo? {
        guard let w = current, Date().timeIntervalSince(w.fetchedAt) < Self.maxAge else { return nil }
        return w
    }

    func fetch() {
        guard let loc = location else { return }
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", loc.latitudeDeg)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", loc.longitudeDeg)),
            URLQueryItem(name: "current", value: "cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,precipitation,snowfall,weather_code"),
        ]
        guard let url = comps.url else { return }
        task?.cancel()
        task = URLSession.shared.dataTask(with: url) { [weak self] data, _, error in
            let parsed = data.flatMap(Self.parse)
            DispatchQueue.main.async {
                guard let self else { return }
                if let parsed {
                    self.current = parsed
                    self.lastError = nil
                } else {
                    self.lastError = error == nil ? "Hava verisi okunamadı" : "Bağlantı yok"
                }
                self.onChange?()
            }
        }
        task?.resume()
    }

    private struct Response: Decodable {
        struct Current: Decodable {
            let cloud_cover: Double?
            let cloud_cover_low: Double?
            let cloud_cover_mid: Double?
            let cloud_cover_high: Double?
            let precipitation: Double?
            let snowfall: Double?
            let weather_code: Int?
        }
        let current: Current
    }

    private static func parse(_ data: Data) -> WeatherInfo? {
        guard let r = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let c = r.current
        let code = c.weather_code ?? 0
        return WeatherInfo(
            cloudCover: (c.cloud_cover ?? 0) / 100,
            lowCloud: (c.cloud_cover_low ?? 0) / 100,
            midCloud: (c.cloud_cover_mid ?? 0) / 100,
            highCloud: (c.cloud_cover_high ?? 0) / 100,
            precipitation: c.precipitation ?? 0,
            isSnow: (c.snowfall ?? 0) > 0 || (71...77).contains(code) || (85...86).contains(code),
            fog: code == 45 || code == 48,
            fetchedAt: Date())
    }
}
