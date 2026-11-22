// Gökyüzü — "Oturum açılışında başlat" via SMAppService.

import Foundation
import ServiceManagement

final class LoginItem: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var message: String?

    init() { refresh() }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            message = nil
        } catch {
            message = Bundle.main.bundleIdentifier == nil
                ? "Yalnız uygulama paketinden (Gokyuzu.app) çalışır."
                : "Ayarlanamadı: \(error.localizedDescription)"
        }
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        if status == .requiresApproval {
            message = "Sistem Ayarları › Genel › Giriş Öğeleri’nden onay ver."
        }
    }
}
