import Foundation
import Testing
@testable import A11yLabelsAuditorCore

private struct Failure: Error, Equatable { var attempt: Int }

@Test func retryStopsAtTheFirstSuccess() throws {
    var attempts = 0, slept: [TimeInterval] = []
    let result = try retrying(waits: [2, 10], sleep: { slept.append($0) }) {
        attempts += 1
        if attempts < 2 { throw Failure(attempt: attempts) }
        return "ok"
    }
    #expect(result == "ok")
    #expect(attempts == 2)
    #expect(slept == [2])
}

@Test func retryNeverHidesAPersistentError() {
    var attempts = 0, slept: [TimeInterval] = []
    #expect(throws: Failure(attempt: 3)) {
        try retrying(waits: [2, 10], sleep: { slept.append($0) }) {
            attempts += 1
            throw Failure(attempt: attempts)
        }
    }
    #expect(slept == [2, 10])
}
