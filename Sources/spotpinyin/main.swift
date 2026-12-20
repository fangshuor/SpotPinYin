import Foundation
import SpotPinyinCore

let args = Array(CommandLine.arguments.dropFirst())
let result = CommandExecutor().execute(args)

if !result.stdout.isEmpty {
    print(result.stdout)
}
if !result.stderr.isEmpty {
    fputs(result.stderr + "\n", stderr)
}
if result.exitCode != 0 {
    exit(result.exitCode)
}
