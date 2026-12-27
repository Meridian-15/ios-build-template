/// Something small to test, so the first green check means something.
struct Greeting: Equatable {
    private(set) var count = 1

    var text: String { count == 1 ? "Hello" : "Hello, \(count) times" }

    mutating func next() { count += 1 }
}
