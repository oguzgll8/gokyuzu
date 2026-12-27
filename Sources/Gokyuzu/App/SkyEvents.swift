// Gökyüzü — upcoming sky events (full/new moon, meteor showers, equinoxes and solstices), computed offline.

import Foundation

struct SkyEvent: Identifiable, Equatable {
    var id: String
    var date: Date
    var title: String
    var symbol: String      // SF Symbol
}

enum SkyEvents {
    /// Events from `date` on, soonest first.
    static func upcoming(from date: Date, location: GeoLocation, limit: Int = 3) -> [SkyEvent] { [] }

    /// Shooting star frequency for this night (1 = ordinary night).
    static func meteorRate(at date: Date, location: GeoLocation) -> Double { 1 }
}
