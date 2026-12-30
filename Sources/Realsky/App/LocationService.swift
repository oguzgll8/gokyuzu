// Realsky — automatic location (CoreLocation, optional) and city search (CLGeocoder).

import Foundation
import CoreLocation

struct PlaceResult: Identifiable, Equatable {
    let id = UUID()
    let location: GeoLocation
    let detail: String      // "Ankara, Türkiye"
}

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Status {
        case idle, askingPermission, denied, servicesOff, locating, unavailable

        var text: String? {
            switch self {
            case .idle: return nil
            case .askingPermission: return L("Konum izni bekleniyor…", "Waiting for location permission…")
            case .denied: return L("Konum izni yok. Şehri elle arayabilirsin.",
                                   "No location permission. You can search for your city instead.")
            case .servicesOff: return L("Konum servisleri kapalı. Sistem Ayarları › Gizlilik ve Güvenlik’ten açabilirsin.",
                                        "Location Services are off. You can turn them on in System Settings › Privacy & Security.")
            case .locating: return L("Konum bulunuyor…", "Finding your location…")
            case .unavailable: return L("Konum alınamadı, tekrar denenecek. Şehri elle de arayabilirsin.",
                                        "Your location could not be found; it will be tried again. You can also search for your city.")
            }
        }
    }

    private enum SearchProblem { case notFound(String), failed }

    @Published private(set) var status: Status = .idle
    @Published private var searchProblem: SearchProblem?
    /// One line for the panel: a search problem first, then the automatic location state.
    var statusText: String? {
        switch searchProblem {
        case .notFound(let q): return L("“\(q)” bulunamadı.", "“\(q)” was not found.")
        case .failed: return L("Arama yapılamadı. İnternet bağlantını kontrol et.",
                               "The search failed. Check your internet connection.")
        case nil: return status.text
        }
    }
    var isLocating: Bool { status == .locating }
    @Published private(set) var isSearching = false
    @Published private(set) var results: [PlaceResult] = []

    /// Delivered for automatic location updates.
    var onAutoLocation: ((GeoLocation) -> Void)?

    private let manager: CLLocationManager
    private let reverseGeocoder = CLGeocoder()
    private let searchGeocoder = CLGeocoder()
    private var wantsAuto = false
    private var refreshTimer: Timer?
    private var hasAsked = false
    private var failures = 0
    private var searchID = 0
    /// Last place known with its city name, kept when the name lookup fails nearby (offline).
    var lastNamed: GeoLocation?

    private static let refreshInterval: TimeInterval = 3 * 3600     // travel

    init(manager: CLLocationManager = CLLocationManager()) {
        self.manager = manager
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    // MARK: Automatic

    func setAutomatic(_ on: Bool) {
        wantsAuto = on
        hasAsked = false
        failures = 0
        refreshTimer?.invalidate()
        refreshTimer = nil
        guard on else {
            manager.stopUpdatingLocation()
            reverseGeocoder.cancelGeocode()
            status = .idle
            return
        }
        requestOnce()
    }

    func requestOnce() {
        guard wantsAuto else { return }
        scheduleRequest(after: Self.refreshInterval)
        switch manager.authorizationStatus {
        case .notDetermined:
            status = .askingPermission
            // Ask once; a prompt the user left unanswered must not come back every few hours.
            guard !hasAsked else { return }
            hasAsked = true
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            showDenied()
        default:
            status = .locating
            manager.requestLocation()
        }
    }

    private func scheduleRequest(after delay: TimeInterval) {
        refreshTimer?.invalidate()
        let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.requestOnce() }
        t.tolerance = delay * 0.05
        RunLoop.main.add(t, forMode: .common)
        refreshTimer = t
    }

    private func showDenied() {
        status = .denied
        // "Denied" also covers Location Services being off; that check can block, so not on the main thread.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard !CLLocationManager.locationServicesEnabled() else { return }
            DispatchQueue.main.async {
                guard let self, self.status == .denied else { return }
                self.status = .servicesOff
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if wantsAuto { requestOnce() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard wantsAuto, let loc = locations.last else { return }
        failures = 0
        reverseGeocoder.cancelGeocode()
        reverseGeocoder.reverseGeocodeLocation(loc, preferredLocale: Self.nameLocale) { [weak self] marks, error in
            DispatchQueue.main.async {
                guard let self, self.wantsAuto, (error as? CLError)?.code != .geocodeCanceled else { return }
                self.deliver(loc, mark: marks?.first)
            }
        }
    }

    private func deliver(_ loc: CLLocation, mark: CLPlacemark?) {
        var geo = GeoLocation(latitudeDeg: loc.coordinate.latitude,
                              longitudeDeg: loc.coordinate.longitude,
                              name: mark.map(Self.shortName) ?? L("Bulunduğun yer", "Your location"),
                              timeZoneID: mark?.timeZone?.identifier ?? TimeZone.current.identifier).rounded
        if mark != nil {
            lastNamed = geo
        } else if let known = lastNamed,
                  loc.distance(from: CLLocation(latitude: known.latitudeDeg, longitude: known.longitudeDeg)) < 10_000 {
            geo.name = known.name
            geo.timeZoneID = known.timeZoneID
        }
        status = .idle
        onAutoLocation?(geo)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard wantsAuto else { return }
        if (error as? CLError)?.code == .denied {
            showDenied()
        } else {
            status = .unavailable
            failures += 1
            if failures <= 3 { scheduleRequest(after: 60 * pow(5, Double(failures - 1))) }   // 1, 5, 25 min
        }
    }

    // MARK: Search

    func search(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchGeocoder.cancelGeocode()
        searchID += 1
        searchProblem = nil
        guard !q.isEmpty else { results = []; isSearching = false; return }
        isSearching = true
        let id = searchID
        searchGeocoder.geocodeAddressString(q, in: nil, preferredLocale: Self.nameLocale) { [weak self] marks, error in
            DispatchQueue.main.async {
                guard let self, id == self.searchID else { return }     // replaced by a newer search
                self.isSearching = false
                let found: [PlaceResult] = (marks ?? []).compactMap { mark in
                    guard let c = mark.location?.coordinate else { return nil }
                    let name = Self.shortName(mark)
                    let tzID = mark.timeZone?.identifier ?? Self.approximateTimeZoneID(longitude: c.longitude)
                    let detail = [name, mark.administrativeArea, mark.country]
                        .compactMap { $0 }
                        .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                        .joined(separator: ", ")
                    return PlaceResult(location: GeoLocation(latitudeDeg: c.latitude, longitudeDeg: c.longitude,
                                                             name: name, timeZoneID: tzID).rounded,
                                       detail: detail)
                }
                self.results = found
                if found.isEmpty {
                    let code = (error as? CLError)?.code
                    self.searchProblem = error == nil || code == .geocodeFoundNoResult ? .notFound(q) : .failed
                }
            }
        }
    }

    func clearResults() {
        searchGeocoder.cancelGeocode()
        searchID += 1
        results = []
        isSearching = false
        searchProblem = nil
    }

    private static var nameLocale: Locale { Locale(identifier: Lang.isTurkish ? "tr_TR" : "en_US") }

    private static func shortName(_ mark: CLPlacemark) -> String {
        mark.locality ?? mark.subAdministrativeArea ?? mark.administrativeArea ?? mark.name ?? mark.country ?? L("Bilinmeyen yer", "Unknown place")
    }

    private static func approximateTimeZoneID(longitude: Double) -> String {
        let hours = Int((longitude / 15).rounded())
        return TimeZone(secondsFromGMT: hours * 3600)?.identifier ?? TimeZone.current.identifier
    }
}
