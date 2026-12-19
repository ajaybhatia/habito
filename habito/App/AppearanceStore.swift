import Foundation
import Observation

@Observable
final class AppearanceStore {
    private let defaults: UserDefaults

    var appearance: AppAppearance {
        didSet {
            appearance.save(to: defaults)
        }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        self.appearance = AppAppearance.load(from: defaults)
    }
}
