import AfterlifeCore
import Foundation

final class SettingsStore: ObservableObject {
    private static let key = "settings.v1"

    @Published var settings: AfterlifeSettings {
        didSet { if settings != oldValue { save() } }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(AfterlifeSettings.self, from: data) {
            settings = saved
        } else {
            settings = AfterlifeSettings()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
