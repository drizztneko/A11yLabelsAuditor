import SwiftUI

struct FixedHabits: View {
    @State private var adding = false

    var body: some View {
        NavigationStack {
            List(habits, id: \.self) { Text($0).foregroundStyle(.primary) }
                .navigationTitle("Habits")
                .toolbar {
                    Button("Add habit", systemImage: "plus") { adding = true }
                        .accessibilityIdentifier("add")
                }
                .navigationDestination(isPresented: $adding) { FixedForm() }
        }
    }
}

private struct FixedForm: View {
    @State private var reminder = true

    var body: some View {
        List {
            Text("Choose when you want to be reminded.").foregroundStyle(.primary)
            Toggle("Daily reminder", isOn: $reminder)
        }
        .navigationTitle("New habit")
    }
}
