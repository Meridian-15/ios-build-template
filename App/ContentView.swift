import SwiftUI

struct ContentView: View {
    @State private var greeting = Greeting()

    var body: some View {
        VStack(spacing: 24) {
            Text(greeting.text)
                .font(.largeTitle.bold())
                .contentTransition(.numericText())
            Button("Say it again") {
                withAnimation { greeting.next() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
