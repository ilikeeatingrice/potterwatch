import Foundation

/// What the weekly job may do. Claude Code calls `potterwatch weekly-guard` before every Bash,
/// Edit and Write call of the job (a PreToolUse hook). A call the guard refuses never runs,
/// whatever the job's other permissions say.
public enum WeeklyGuard {
    /// Commands that only read (or, for `home`, create the tool's own folder).
    public static let readCommands: Set<String> = [
        "help", "home", "list", "history", "episodes", "search", "suggestions", "removed",
    ]
    /// Characters that let one shell command start another, or substitute output.
    static let shellCharacters: Set<Character> = [";", "&", "|", "<", ">", "`", "$", "\\", "\n", "\r"]
    static let programs: Set<String> = ["potterwatch", "/usr/local/bin/potterwatch"]

    /// Why the call described by `input` (the hook's JSON on standard input) may not run, or nil
    /// when it may. Input that cannot be read is refused.
    public static func denial(input: Data, home: PotterwatchHome, dryRun: Bool) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              let tool = object["tool_name"] as? String
        else { return "The weekly guard could not read the tool call, so it may not run." }
        let toolInput = object["tool_input"] as? [String: Any] ?? [:]
        switch tool {
        case "Bash":
            return denial(command: toolInput["command"] as? String ?? "", dryRun: dryRun)
        case "Edit", "Write", "MultiEdit", "NotebookEdit":
            let path = (toolInput["file_path"] ?? toolInput["notebook_path"]) as? String ?? ""
            return denial(file: path, home: home, dryRun: dryRun)
        default:
            // Reads stay inside the working folder: the job runs with --restricted.
            return nil
        }
    }

    /// Only one plain `potterwatch` command: a read command, or `add <directory id> --suggest
    /// weekly` without `--again`. A dry run may not add.
    public static func denial(command: String, dryRun: Bool) -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        if let bad = trimmed.first(where: { shellCharacters.contains($0) }) {
            let shown = bad == "\n" || bad == "\r" ? "a line break" : "'\(bad)'"
            return "The weekly job runs one plain potterwatch command at a time: no \(shown)."
        }
        let words = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        guard let program = words.first, programs.contains(program) else {
            return "The weekly job runs only potterwatch commands."
        }
        guard words.count > 1 else { return "potterwatch needs a command." }
        let command = words[1]
        if readCommands.contains(command) { return nil }
        guard command == "add" else {
            return "The weekly job may not run 'potterwatch \(command)'."
        }
        if dryRun { return "This is a dry run: nothing is added. Print the add command instead." }
        guard let flag = words.firstIndex(of: "--suggest"), flag + 1 < words.count,
              words[flag + 1] == "weekly"
        else { return "The weekly job adds a show only with --suggest weekly." }
        if words.contains("--again") {
            return "The weekly job never suggests a show again: no --again."
        }
        // The show must be the directory id `potterwatch search` returned, right after `add`:
        // a feed address or a link typed into the weekly run is refused (deviations-08.md).
        guard words.count > 2, !words[2].isEmpty,
              words[2].allSatisfy({ $0.isASCII && $0.isNumber })
        else {
            return "The weekly job adds a show only by the directory id from potterwatch search: "
                + "potterwatch add <digits> --suggest weekly ..."
        }
        return nil
    }

    /// Only the taste notes and Markdown files directly in the weekly folder. A dry run writes
    /// nothing.
    public static func denial(file: String, home: PotterwatchHome, dryRun: Bool) -> String? {
        if dryRun { return "This is a dry run: no file is written. Print the text instead." }
        let target = components(URL(fileURLWithPath: file).path)
        if target == components(home.taste.path) { return nil }
        if Array(target.dropLast()) == components(home.weekly.path),
           let name = target.last, name.hasSuffix(".md"), name != ".md" {
            return nil
        }
        return "The weekly job may write only \(home.taste.path) and .md files in "
            + "\(home.weekly.path)."
    }

    /// The parts of an absolute path with `.` and `..` worked out by hand. Foundation's
    /// standardizing is not used: it drops a leading `/private` only for paths that exist.
    static func components(_ path: String) -> [String] {
        var parts: [String] = []
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." { _ = parts.popLast(); continue }
            parts.append(String(part))
        }
        return parts
    }
}
