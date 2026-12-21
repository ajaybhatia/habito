import Foundation

final class TestClock: Clock, @unchecked Sendable {
    var current: Date

    init(_ date: Date) {
        self.current = date
    }

    func now() -> Date {
        current
    }
}
