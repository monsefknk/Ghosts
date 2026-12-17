import Foundation
import GhostsKit

enum Ghosts { static let version = "0.1.0" }

let usage = """
ghosts \(Ghosts.version) · what runs in the background on your Mac, and what deleted apps left behind

USAGE
  ghosts                Every launch agent and daemon outside /System: when it runs, whether it's
                        running, which app it belongs to and who signed it
  ghosts --leftovers    Only the jobs whose app or script is gone, with the commands to remove them
  ghosts --json         Everything as JSON
  ghosts --folder DIR   Check the property lists in DIR instead, as if they were your own agents

OPTIONS
  --no-color, --version

EXIT STATUS
  0 nothing left behind · 1 something left behind · 2 error

Ghosts only reads. It never unloads or deletes anything.
"""

var rest = Array(CommandLine.arguments.dropFirst())
var folder: String?
if let i = rest.firstIndex(of: "--folder") {
    guard i + 1 < rest.count else {
        Terminal.fail("--folder needs a folder of launchd property lists")
        exit(2)
    }
    folder = rest[i + 1]
    rest.removeSubrange(i...(i + 1))
}
let arguments = Set(rest)
let known: Set = ["--leftovers", "--json", "--no-color", "--version", "-v", "--help", "-h"]
if let unknown = arguments.subtracting(known).first {
    Terminal.fail("unknown option \(unknown). Run 'ghosts --help' for the options.")
    exit(2)
}
if arguments.contains("--version") || arguments.contains("-v") {
    Terminal.say("ghosts \(Ghosts.version)")
    exit(0)
}
if arguments.contains("--help") || arguments.contains("-h") {
    Terminal.say(usage)
    exit(0)
}

var custom: [(path: String, scope: Job.Scope)]?
if let folder {
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
        Terminal.fail("no folder at \(folder)")
        exit(2)
    }
    custom = [(folder, .user)]
}

var findings = Inventory.standard(folders: custom).scan()
let anyLeftover = findings.contains(where: \.isLeftover)
if arguments.contains("--leftovers") { findings = findings.filter(\.isLeftover) }
let style = Style(on: Terminal.colorEnabled(disabled: arguments.contains("--no-color") || arguments.contains("--json")))

if arguments.contains("--json") {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? encoder.encode(findings) { Terminal.say(String(decoding: data, as: UTF8.self)) }
} else {
    if findings.isEmpty && !arguments.contains("--leftovers") {
        Terminal.say("No launch agents or daemons outside /System.")
    } else if !findings.isEmpty {
        Terminal.say(Format.report(findings, folder: folder, style: style))
        Terminal.say()
    }
    Terminal.say(Format.summary(findings, style: style))
}
exit(anyLeftover ? 1 : 0)
