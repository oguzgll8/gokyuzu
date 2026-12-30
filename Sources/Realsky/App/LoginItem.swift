// Realsky — "Oturum açılışında başlat" via SMAppService.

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
                ? L("Yalnız uygulama paketinden (Realsky.app) çalışır.", "Works only from the app itself (Realsky.app).")
                : L("Ayarlanamadı: \(error.localizedDescription)", "Could not be changed: \(error.localizedDescription)")
        }
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        if status == .requiresApproval {
            message = L("Sistem Ayarları › Genel › Giriş Öğeleri’nden onay ver.",
                        "Approve it in System Settings › General › Login Items.")
        } else if isEnabled {
            message = nil
        }
    }
}
