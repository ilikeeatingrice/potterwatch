import Testing
@testable import PotterwatchCLI

@Suite struct ArgumentsTests {
    @Test func splitsCommandPositionalsOptionsAndTheJsonFlag() throws {
        let arguments = try Arguments.parse(
            ["search", "chip", "design", "--limit", "5", "--json"])
        #expect(arguments.command == "search")
        #expect(arguments.positionals == ["chip", "design"])
        #expect(arguments.options == ["--limit": "5"])
        #expect(arguments.json)
    }

    @Test func optionsMayComeBeforeTheCommand() throws {
        let arguments = try Arguments.parse(["--json", "list"])
        #expect(arguments.command == "list")
        #expect(arguments.positionals.isEmpty)
        #expect(arguments.json)
    }

    @Test func noArgumentsMeansNoCommand() throws {
        #expect(try Arguments.parse([]).command == nil)
    }

    @Test func anOptionWithoutItsValueIsAnError() {
        #expect(throws: ArgumentError(message: "--note needs a value.")) {
            _ = try Arguments.parse(["add", "https://example.com/feed.xml", "--note"])
        }
    }

    @Test func anUnknownOptionIsAnError() {
        #expect(throws: ArgumentError(message: "Unknown option --loud.")) {
            _ = try Arguments.parse(["list", "--loud"])
        }
    }

    @Test func intReadsAPositiveNumberOrFallsBack() throws {
        let arguments = try Arguments.parse(["new", "--days", "7"])
        #expect(try arguments.int("--days", default: 2) == 7)
        #expect(try arguments.int("--limit", default: 10) == 10)
    }

    @Test func intRejectsTextAndZero() throws {
        let text = try Arguments.parse(["new", "--days", "soon"])
        #expect(throws: ArgumentError(message: "--days needs a whole number above 0.")) {
            _ = try text.int("--days", default: 2)
        }
        let zero = try Arguments.parse(["new", "--days", "0"])
        #expect(throws: ArgumentError(message: "--days needs a whole number above 0.")) {
            _ = try zero.int("--days", default: 2)
        }
    }
}
