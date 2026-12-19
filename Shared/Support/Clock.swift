import Foundation

nonisolated protocol Clock: Sendable {
    func now() -> Date
}

nonisolated struct SystemClock: Clock {
    init() {}

    func now() -> Date {
        Date()
    }
}
