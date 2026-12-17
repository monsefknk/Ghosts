import Foundation

/// What launchd says about jobs, from `launchctl` commands that need no root.
public struct Launchd: Sendable {
    /// Jobs loaded in your login session: label → pid while running.
    public var userJobs: [String: Int?]
    public var disabledUser: Set<String>
    public var disabledSystem: Set<String>

    public init(userJobs: [String: Int?] = [:], disabledUser: Set<String> = [], disabledSystem: Set<String> = []) {
        self.userJobs = userJobs
        self.disabledUser = disabledUser
        self.disabledSystem = disabledSystem
    }

    public static func snapshot() -> Launchd {
        Launchd(userJobs: parseList(run(["list"])),
                disabledUser: parseDisabled(run(["print-disabled", "gui/\(getuid())"])),
                disabledSystem: parseDisabled(run(["print-disabled", "system"])))
    }

    public func state(of job: Job) -> Finding.State {
        switch job.scope {
        case .user, .allUsers:
            if disabledUser.contains(job.label) { return .disabled }
            if let entry = userJobs[job.label] {
                if let pid = entry { return .running(pid: pid) }
                return .loaded
            }
        case .system:
            if disabledSystem.contains(job.label) { return .disabled }
            if let state = Launchd.parsePrint(Launchd.run(["print", "system/\(job.label)"])) { return state }
        }
        return job.disabledInPlist ? .disabled : .notLoaded
    }

    /// `launchctl list`: "PID<tab>Status<tab>Label" lines, PID "-" when not running.
    static func parseList(_ text: String) -> [String: Int?] {
        var jobs: [String: Int?] = [:]
        for line in text.split(separator: "\n").dropFirst() {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count >= 3 else { continue }
            // "-" when loaded but not running: keep the label with no pid.
            let pid: Int? = Int(fields[0])
            jobs.updateValue(pid, forKey: String(fields[2]))
        }
        return jobs
    }

    /// `launchctl print-disabled`: `"label" => disabled` (older macOS: `=> true`).
    static func parseDisabled(_ text: String) -> Set<String> {
        var labels: Set<String> = []
        for line in text.split(separator: "\n") {
            guard let arrow = line.range(of: "\" => ") else { continue }
            let value = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
            guard value == "disabled" || value == "true", let open = line.firstIndex(of: "\"") else { continue }
            labels.insert(String(line[line.index(after: open)..<arrow.lowerBound]))
        }
        return labels
    }

    /// `launchctl print system/<label>`: nil when launchd doesn't know the job.
    static func parsePrint(_ text: String) -> Finding.State? {
        guard text.contains("state = ") else { return nil }
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("pid = "), let pid = Int(trimmed.dropFirst(6)) { return .running(pid: pid) }
        }
        return .loaded
    }

    static func run(_ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
