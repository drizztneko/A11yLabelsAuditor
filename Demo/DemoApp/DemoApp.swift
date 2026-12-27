import SwiftUI

/// The same small habit tracker twice: `-variant broken` has accessibility bugs on purpose, the default does not.
@main
struct DemoApp: App {
    private let broken = UserDefaults.standard.string(forKey: "variant") == "broken"

    var body: some Scene {
        WindowGroup {
            if broken { BrokenHabits() } else { FixedHabits() }
        }
    }
}

let habits = ["Drink water", "Read 10 pages", "Go for a walk"]
