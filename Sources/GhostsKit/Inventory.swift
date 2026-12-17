import AppKit
import Foundation

public struct Finding: Codable, Sendable, Equatable {
    public enum State: Codable, Sendable, Equatable {
        case running(pid: Int)
        /// Loaded, waiting for its trigger.
        case loaded
        case notLoaded
        case disabled
    }

    public enum Problem: Codable, Sendable, Equatable {
        /// The program or script it starts is gone.
        case missing(String)
        /// The app it came with isn't installed any more.
        case appGone(String)
        /// An unsigned program, which matters most for jobs that run as root.
        case unsigned
        /// Signed, but the program no longer matches its signature.
        case brokenSignature
    }

    public var job: Job
    public var state: State
    /// Who signed the program or app; nil for scripts and missing programs.
    public var signature: Signature?
    /// The app it belongs to, when Ghosts can tell.
    public var app: String?
    public var problems: [Problem]

    /// Left behind by something that's gone.
    public var isLeftover: Bool {
        problems.contains { problem in
            switch problem {
            case .missing, .appGone: return true
            case .unsigned, .brokenSignature: return false
            }
        }
    }
}

/// Finds launchd jobs and checks each one.
public struct Inventory: Sendable {
    public var folders: [(path: String, scope: Job.Scope)]
    /// Bundle ID → the installed app's path.
    public var locateApp: @Sendable (String) -> String?
    public var state: @Sendable (Job) -> Finding.State
    public var fileExists: @Sendable (String) -> Bool

    public init(folders: [(path: String, scope: Job.Scope)],
                locateApp: @escaping @Sendable (String) -> String?,
                state: @escaping @Sendable (Job) -> Finding.State,
                fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) {
        self.folders = folders
        self.locateApp = locateApp
        self.state = state
        self.fileExists = fileExists
    }

    /// Your agents, every user's agents and the system daemons (or the folders given), with launchd's view of them.
    public static func standard(folders custom: [(path: String, scope: Job.Scope)]? = nil, home: String = NSHomeDirectory()) -> Inventory {
        let launchd = Launchd.snapshot()
        let folders = custom ?? [(home + "/Library/LaunchAgents", .user), ("/Library/LaunchAgents", .allUsers), ("/Library/LaunchDaemons", .system)]
        let lock = NSLock()
        return Inventory(folders: folders,
                         locateApp: { id in
                             // Jobs are checked in parallel; ask Launch Services one question at a time.
                             lock.lock()
                             defer { lock.unlock() }
                             return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.path
                         },
                         state: { launchd.state(of: $0) })
    }

    public func jobs() -> [Job] {
        var jobs: [Job] = []
        for (path, scope) in folders {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
            for name in names.sorted() where name.hasSuffix(".plist") {
                if let job = Job(plist: (path as NSString).appendingPathComponent(name), scope: scope) { jobs.append(job) }
            }
        }
        return jobs
    }

    public func scan() -> [Finding] {
        let jobs = jobs()
        let collected = Collected()
        // Checking signatures is the slow part, so jobs are checked in parallel.
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            collected.set(i, assess(jobs[i]))
        }
        return (0..<jobs.count).compactMap { collected.get($0) }
    }

    public func assess(_ job: Job) -> Finding {
        var problems: [Finding.Problem] = []
        var app: String?
        var signature: Signature?

        if let bundle = job.appBundle {
            app = Inventory.appName(bundle)
            if !fileExists(bundle) { problems.append(.appGone(app ?? bundle)) }
        } else if !job.associatedBundleIDs.isEmpty {
            if let path = job.associatedBundleIDs.lazy.compactMap(locateApp).first {
                app = Inventory.appName(path)
            } else {
                problems.append(.appGone(job.associatedBundleIDs[0]))
            }
        } else {
            app = guessApp(label: job.label)
        }

        if let target = job.target, problems.isEmpty {
            if !fileExists(target) {
                problems.append(.missing(target))
            } else if target == job.program || job.appBundle != nil {
                // Programs and apps carry a signature; scripts don't.
                let signed = Signature.of(target)
                signature = signed
                if signed == .unsigned { problems.append(.unsigned) }
                if case .broken = signed { problems.append(.brokenSignature) }
            }
        }
        return Finding(job: job, state: state(job), signature: signature, app: app, problems: problems)
    }

    /// com.example.app.helper → the app whose bundle ID is com.example.app, if installed.
    func guessApp(label: String) -> String? {
        var parts = label.split(separator: ".").map(String.init)
        while parts.count >= 3 {
            if let path = locateApp(parts.joined(separator: ".")) { return Inventory.appName(path) }
            parts.removeLast()
        }
        return nil
    }

    static func appName(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}

/// Results from parallel checks, in order.
final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Int: Finding] = [:]

    func set(_ index: Int, _ finding: Finding) {
        lock.lock()
        items[index] = finding
        lock.unlock()
    }

    func get(_ index: Int) -> Finding? {
        lock.lock()
        defer { lock.unlock() }
        return items[index]
    }
}
