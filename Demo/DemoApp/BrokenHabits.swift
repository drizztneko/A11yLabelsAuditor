import SwiftUI

struct BrokenHabits: View {
    @State private var adding = false

    var body: some View {
        if adding { BrokenForm() } else { list }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Text("Habits").font(.system(size: 28, weight: .bold)) // Ignores Dynamic Type.
                Spacer()
                Button { adding = true } label: {
                    Image("plus-icon").resizable().frame(width: 18, height: 18) // Tiny target.
                }
                .accessibilityLabel("") // No name for VoiceOver.
                .accessibilityIdentifier("add")
            }
            ForEach(habits, id: \.self) { habit in
                Text(habit).foregroundStyle(Color(white: 0.78)) // Low contrast on white.
            }
            Spacer()
        }
        .padding()
        .background(Color.white) // Ignores dark mode.
    }
}

private struct BrokenForm: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("New habit").font(.title.bold()).foregroundStyle(.black)
            Text("Choose when you want to be reminded.")
                .foregroundStyle(.black)
                .lineLimit(1)
                .frame(width: 160, height: 20) // Clips long or large text.
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.white)
    }
}
