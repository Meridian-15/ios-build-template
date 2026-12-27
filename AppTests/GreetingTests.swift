import Testing
@testable import App

struct GreetingTests {
    @Test func countsHowOftenItWasSaid() {
        var greeting = Greeting()
        #expect(greeting.text == "Hello")
        greeting.next()
        #expect(greeting.text == "Hello, 2 times")
    }
}
