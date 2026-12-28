import Foundation

/// Runs `operation` until it succeeds, waiting between attempts. Throws the last error once `waits` runs out.
package func retrying<Result>(
    waits: [TimeInterval],
    sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
    _ operation: () throws -> Result
) throws -> Result {
    for wait in waits {
        if let result = try? operation() { return result }
        sleep(wait)
    }
    return try operation()
}
