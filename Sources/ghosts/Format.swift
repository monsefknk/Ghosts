import Foundation
import GhostsKit

/// "/Users/me/x" → "~/x".
func abbreviate(_ path: String) -> String {
    let home = NSHomeDirectory()
    guard path.hasPrefix("\(home)/") else { return path }
    return "~\(path.dropFirst(home.count))"
}

/// A path ready to paste into a shell: "~" stays expandable, spaces and the like are escaped.
func shellPath(_ path: String) -> String {
    var escaped = ""
    for character in abbreviate(path) {
        if " '\"()&;$`!*?[]{}<>|#\\".contains(character) { escaped.append("\\") }
        escaped.append(character)
    }
    return escaped
}

func plural(_ count: Int, _ noun: String) -> String { "\(count) \(noun)\(count == 1 ? "" : "s")" }

enum Format {
    static func heading(_ scope: Job.Scope) -> (title: String, place: String) {
        switch scope {
        case .user: return ("Your agents", "~/Library/LaunchAgents · run as you")
        case .allUsers: return ("Agents for every user", "/Library/LaunchAgents · run as whoever logs in")
        case .system: return ("System daemons", "/Library/LaunchDaemons · run as root")
        }
    }

    static func state(_ state: Finding.State) -> String {
        switch state {
        case .running(let pid): return "running (\(pid))"
        case .loaded: return "waiting"
        case .notLoaded: return "not loaded"
        case .disabled: return "disabled"
        }
    }

    static func level(_ f: Finding) -> Level {
        if f.isLeftover { return .bad }
        if !f.problems.isEmpty { return .warning }
        if case .running = f.state { return .good }
        return .info
    }

    static func signer(_ signature: Signature) -> String {
        switch signature {
        case .apple: return "signed by Apple"
        case .developer(let name): return "signed by \(name)"
        case .adHoc: return "ad-hoc signed"
        case .unsigned: return "unsigned"
        case .broken(let name): return "signed by \(name), but modified"
        }
    }

    static func detail(_ f: Finding) -> String {
        if let problem = f.problems.first {
            switch problem {
            case .appGone(let app):
                // A bundle ID when the job only named its app.
                let named = app.contains(".") && !app.contains(" ") ? "its app (\(app))" : app
                return "left behind: \(named) is no longer installed"
            case .missing(let path): return "left behind: \(abbreviate(path)) is gone"
            case .unsigned: return f.job.scope == .system ? "unsigned program, runs as root" : "unsigned program"
            case .brokenSignature: return "modified since it was signed" + (f.signature.map { " (\(signer($0)))" } ?? "")
            }
        }
        var parts: [String] = []
        if let app = f.app { parts.append(app) }
        if let signature = f.signature {
            parts.append(signer(signature))
        } else if let launcher = f.job.launcher {
            parts.append("via \(launcher)")
        }
        return parts.joined(separator: " · ")
    }

    /// `folder`: the folder given with --folder, which replaces the usual headings.
    static func report(_ findings: [Finding], folder: String? = nil, style st: Style) -> String {
        let labelWidth = min(max(findings.map(\.job.label.count).max() ?? 0, 12), 44)
        let whenWidth = min(max(findings.map(\.job.when.count).max() ?? 0, 10), 28)
        var lines: [String] = []
        for scope in [Job.Scope.user, .allUsers, .system] {
            let group = findings.filter { $0.job.scope == scope }
            if group.isEmpty { continue }
            if !lines.isEmpty { lines.append("") }
            if let folder {
                lines.append(st.bold("Jobs in \(abbreviate(folder))") + "  " + st.dim("checked as if they were your agents"))
            } else {
                let heading = heading(scope)
                lines.append(st.bold(heading.title) + "  " + st.dim(heading.place))
            }
            for f in group {
                let level = level(f)
                var label = f.job.label
                if label.count > labelWidth { label = String(label.prefix(labelWidth - 1)) + "…" }
                let detail = level == .good || level == .info ? st.dim(detail(f)) : st.tint(detail(f), level)
                lines.append("  " + st.mark(level) + " " + label.padded(labelWidth) + "  " + state(f.state).padded(16) + f.job.when.padded(whenWidth) + "  " + detail)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// The commands that remove a leftover: unload it if launchd has it, then move its file to the Trash.
    static func removal(_ f: Finding) -> [String] {
        var commands: [String] = []
        if f.state != .notLoaded {
            let target = f.job.scope == .system ? "system/\(f.job.label)" : "gui/\(getuid())/\(f.job.label)"
            commands.append((f.job.scope == .system ? "sudo " : "") + "launchctl bootout " + target)
        }
        commands.append((f.job.scope == .user ? "" : "sudo ") + "mv " + shellPath(f.job.plist) + " ~/.Trash/")
        return commands
    }

    static func summary(_ findings: [Finding], style st: Style) -> String {
        let leftovers = findings.filter(\.isLeftover)
        let warnings = findings.filter { !$0.isLeftover && !$0.problems.isEmpty }
        var lines: [String] = []
        if leftovers.isEmpty {
            lines.append(st.mark(.good) + " Nothing left behind: every job's program is where it should be.")
        } else {
            let count = plural(leftovers.count, "job")
            lines.append(st.mark(.bad) + " " + st.bold(count + " left behind") + " by apps or scripts that are gone, so they can't run.")
            lines.append("  To remove one, unload it and move its file to the Trash:")
            for f in leftovers {
                lines.append("")
                lines.append("    " + st.dim("# " + f.job.label))
                for command in removal(f) { lines.append("    " + command) }
            }
        }
        if !warnings.isEmpty {
            lines.append(st.mark(.warning) + " " + plural(warnings.count, "job") + " worth a look: unsigned or modified programs that start on their own.")
        }
        return lines.joined(separator: "\n")
    }
}
