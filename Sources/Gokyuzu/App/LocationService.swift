// Gökyüzü — automatic location (CoreLocation, optional) and city search (CLGeocoder).

import Foundation
import CoreLocation

struct PlaceResult: Identifiable, Equatable {
    let id = UUID()
    let location: GeoLocation
    let detail: String      // "Ankara, Türkiye"
}

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var statusText: String?
    @Published private(set) var isLocating = false
    @Published private(set) var isSearching = false
    @Published private(set) var results: [PlaceResult] = []

    /// Delivered for automatic location updates.
    var onAutoLocation: ((GeoLocation) -> Void)?

    private let manager = CLLocationManager()
    private let reverseGeocoder = CLGeocoder()
    private let searchGeocoder = CLGeocoder()
    private var wantsAuto = false
    private var refreshTimer: Timer?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    // MARK: Automatic

    func setAutomatic(_ on: Bool) {
        wantsAuto = on
        refreshTimer?.invalidate()
        refreshTimer = nil
        guard on else {
            manager.stopUpdatingLocation()
            isLocating = false
            statusText = nil
            return
        }
        guard CLLocationManager.locationServicesEnabled() else {
            statusText = "Konum servisleri kapalı. Sistem Ayarları › Gizlilik’ten açabilirsin."
            return
        }
        requestOnce()
        // Re-check every 3 hours (travel).
        let t = Timer(timeInterval: 3 * 3600, repeats: true) { [weak self] _ in self?.requestOnce() }
        RunLoop.main.add(t, forMode: .common)
        refreshTimer = t
    }

    func requestOnce() {
        guard wantsAuto else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            statusText = "Konum izni bekleniyor…"
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            isLocating = false
            statusText = "Konum izni yok. Şehri elle arayabilirsin."
        default:
            isLocating = true
            statusText = "Konum bulunuyor…"
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if wantsAuto { requestOnce() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard wantsAuto, let loc = locations.last else { return }
        reverseGeocoder.cancelGeocode()
        reverseGeocoder.reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "tr_TR")) { [weak self] marks, _ in
            DispatchQueue.main.async {
                guard let self, self.wantsAuto else { return }
                self.isLocating = false
                let mark = marks?.first
                let geo = GeoLocation(latitudeDeg: loc.coordinate.latitude,
                                      longitudeDeg: loc.coordinate.longitude,
                                      name: mark.map(Self.shortName) ?? "Bulunduğun yer",
                                      timeZoneID: mark?.timeZone?.identifier ?? TimeZone.current.identifier)
                self.statusText = nil
                self.onAutoLocation?(geo)
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        isLocating = false
        if let e = error as? CLError, e.code == .denied {
            statusText = "Konum izni yok. Şehri elle arayabilirsin."
        } else {
            statusText = "Konum alınamadı. Biraz sonra tekrar denenecek."
        }
    }

    // MARK: Search

    func search(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchGeocoder.cancelGeocode()
        guard !q.isEmpty else { results = []; isSearching = false; return }
        isSearching = true
        searchGeocoder.geocodeAddressString(q, in: nil, preferredLocale: Locale(identifier: "tr_TR")) { [weak self] marks, error in
            DispatchQueue.main.async {
                guard let self else { return }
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
                                                             name: name, timeZoneID: tzID),
                                       detail: detail)
                }
                self.results = found
                if found.isEmpty {
                    self.statusText = error == nil || (error as? CLError)?.code == .geocodeFoundNoResult
                        ? "“\(q)” bulunamadı."
                        : "Arama yapılamadı. İnternet bağlantını kontrol et."
                } else if !self.wantsAuto {
                    self.statusText = nil
                }
            }
        }
    }

    func clearResults() {
        searchGeocoder.cancelGeocode()
        results = []
        isSearching = false
        if !wantsAuto { statusText = nil }
    }

    private static func shortName(_ mark: CLPlacemark) -> String {
        mark.locality ?? mark.subAdministrativeArea ?? mark.administrativeArea ?? mark.name ?? mark.country ?? "Bilinmeyen yer"
    }

    private static func approximateTimeZoneID(longitude: Double) -> String {
        let hours = Int((longitude / 15).rounded())
        return TimeZone(secondsFromGMT: hours * 3600)?.identifier ?? TimeZone.current.identifier
    }
}
