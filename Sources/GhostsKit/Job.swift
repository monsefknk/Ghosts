import Foundation

/// One launchd job: a property list in a LaunchAgents or LaunchDaemons folder.
public struct Job: Codable, Sendable, Equatable {
    public enum Scope: String, Codable, Sendable {
        /// ~/Library/LaunchAgents: runs as you.
        case user
        /// /Library/LaunchAgents: runs as each user who logs in.
        case allUsers
        /// /Library/LaunchDaemons: runs as root, without anyone logged in.
        case system
    }

    public enum Trigger: String, Codable, Sendable {
        case atLoad, keptAlive, interval, calendar, watchPaths, onDemand
    }

    public var label: String
    public var plist: String
    public var scope: Scope
    /// The executable launchd starts.
    public var program: String?
    public var arguments: [String]
    /// The file the job depends on: the program, or the script an interpreter runs.
    public var target: String?
    public var triggers: [Trigger]
    public var intervalSeconds: Int?
    /// `Disabled` set in the property list itself.
    public var disabledInPlist: Bool
    /// The apps the job belongs to, when the developer says (macOS 13+ `AssociatedBundleIdentifiers`).
    public var associatedBundleIDs: [String]

    /// Programs that run something else: what can go missing is their argument.
    static let interpreters: Set = ["sh", "bash", "zsh", "dash", "python", "python3", "perl", "ruby", "node", "osascript", "env", "open"]
}

extension Job {
    /// Reads a job from its property list; `plist` is kept as given, relative or not.
    public init?(plist path: String, scope: Scope) {
        guard let data = FileManager.default.contents(atPath: path),
              let dictionary = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { return nil }
        self.init(dictionary: dictionary, plist: path, scope: scope)
    }

    public init?(dictionary d: [String: Any], plist: String, scope: Scope) {
        guard let label = d["Label"] as? String, !label.isEmpty else { return nil }
        self.label = label
        self.plist = plist
        self.scope = scope
        arguments = d["ProgramArguments"] as? [String] ?? []
        program = (d["Program"] as? String) ?? arguments.first
        target = program
        if let program, Job.interpreters.contains((program as NSString).lastPathComponent) {
            // For `sh /path/script.sh` or `open -a /Applications/X.app` the argument is what can go missing.
            target = arguments.dropFirst().first(where: { $0.hasPrefix("/") })
        }

        var triggers: [Trigger] = []
        if d["RunAtLoad"] as? Bool == true { triggers.append(.atLoad) }
        if d["KeepAlive"] as? Bool == true || d["KeepAlive"] is [String: Any] { triggers.append(.keptAlive) }
        if let interval = d["StartInterval"] as? Int {
            triggers.append(.interval)
            intervalSeconds = interval
        }
        if d["StartCalendarInterval"] != nil { triggers.append(.calendar) }
        if d["WatchPaths"] != nil || d["QueueDirectories"] != nil { triggers.append(.watchPaths) }
        if triggers.isEmpty { triggers.append(.onDemand) }
        self.triggers = triggers

        disabledInPlist = d["Disabled"] as? Bool ?? false
        if let list = d["AssociatedBundleIdentifiers"] as? [String] {
            associatedBundleIDs = list
        } else if let one = d["AssociatedBundleIdentifiers"] as? String {
            associatedBundleIDs = [one]
        } else {
            associatedBundleIDs = []
        }
    }

    /// When it runs, in words.
    public var when: String {
        var parts: [String] = []
        for trigger in triggers {
            switch trigger {
            case .atLoad: parts.append(scope == .system ? "at startup" : "at login")
            case .keptAlive: parts.append("kept running")
            case .interval: parts.append(Job.every(intervalSeconds ?? 0))
            case .calendar: parts.append("on a schedule")
            case .watchPaths: parts.append("when files change")
            case .onDemand: parts.append("on demand")
            }
        }
        return parts.joined(separator: ", ")
    }

    static func every(_ seconds: Int) -> String {
        if seconds > 0, seconds % 86400 == 0 { return seconds == 86400 ? "daily" : "every \(seconds / 86400) days" }
        if seconds > 0, seconds % 3600 == 0 { return seconds == 3600 ? "hourly" : "every \(seconds / 3600) h" }
        if seconds >= 60, seconds % 60 == 0 { return "every \(seconds / 60) min" }
        return "every \(seconds) s"
    }

    /// The .app bundle the target is or lives in, if any.
    public var appBundle: String? {
        guard let target else { return nil }
        if target.hasSuffix(".app") { return target }
        guard let range = target.range(of: ".app/") else { return nil }
        return String(target[..<range.lowerBound]) + ".app"
    }

    /// The interpreter or launcher (`sh`, `python3`, `open`…) when the job runs through one.
    public var launcher: String? {
        guard let program else { return nil }
        let name = (program as NSString).lastPathComponent
        return Job.interpreters.contains(name) ? name : nil
    }
}
