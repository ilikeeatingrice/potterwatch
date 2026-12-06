import Foundation

struct ArgumentError: Error, Equatable {
    let message: String
}

struct Arguments: Equatable {
    var command: String?
    var positionals: [String] = []
    var options: [String: String] = [:]
    var json = false
    var fetch = false
    var repair = false
    var again = false
    var dryRun = false

    /// Options that take a value. `--json`, `--fetch`, `--repair`, `--again` and `--dry-run` are
    /// the flags without one.
    static let valueOptions: Set<String> = [
        "--limit", "--days", "--note", "--show", "--suggest", "--reason", "--like",
    ]

    static func parse(_ raw: [String]) throws -> Arguments {
        var arguments = Arguments()
        var index = 0
        while index < raw.count {
            let token = raw[index]
            if token == "--json" {
                arguments.json = true
            } else if token == "--fetch" {
                arguments.fetch = true
            } else if token == "--repair" {
                arguments.repair = true
            } else if token == "--again" {
                arguments.again = true
            } else if token == "--dry-run" {
                arguments.dryRun = true
            } else if valueOptions.contains(token) {
                guard index + 1 < raw.count else {
                    throw ArgumentError(message: "\(token) needs a value.")
                }
                arguments.options[token] = raw[index + 1]
                index += 1
            } else if token.hasPrefix("--") {
                throw ArgumentError(message: "Unknown option \(token).")
            } else if arguments.command == nil {
                arguments.command = token
            } else {
                arguments.positionals.append(token)
            }
            index += 1
        }
        return arguments
    }

    func int(_ name: String, default fallback: Int) throws -> Int {
        guard let raw = options[name] else { return fallback }
        guard let value = Int(raw), value > 0 else {
            throw ArgumentError(message: "\(name) needs a whole number above 0.")
        }
        return value
    }
}
