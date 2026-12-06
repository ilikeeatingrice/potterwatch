import Foundation
import PotterwatchCLI
import PotterwatchCore

let environment = CLIEnvironment(
    folder: .resolve(),
    transport: URLSessionTransport(),
    cloud: CLIEnvironment.cloudAccess(environment: ProcessInfo.processInfo.environment),
    home: .resolve())
let result = await CLI.run(Array(CommandLine.arguments.dropFirst()), env: environment)
if !result.stdout.isEmpty {
    print(result.stdout)
}
if !result.stderr.isEmpty {
    FileHandle.standardError.write(Data((result.stderr + "\n").utf8))
}
exit(result.exitCode)
