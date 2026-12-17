import XCTest
@testable import GhostsKit

final class JobTests: XCTestCase {
    func testProgramArgumentsAndTriggers() throws {
        let job = try XCTUnwrap(Job(dictionary: ["Label": "com.example.sync", "ProgramArguments": ["/Applications/Example.app/Contents/MacOS/sync", "--quiet"],
                                                 "RunAtLoad": true, "StartInterval": 900], plist: "/x.plist", scope: .user))
        XCTAssertEqual(job.program, "/Applications/Example.app/Contents/MacOS/sync")
        XCTAssertEqual(job.target, job.program)
        XCTAssertEqual(job.appBundle, "/Applications/Example.app")
        XCTAssertEqual(job.triggers, [.atLoad, .interval])
        XCTAssertEqual(job.when, "at login, every 15 min")
    }

    func testProgramKeyWinsAndDaemonsStartAtStartup() throws {
        let job = try XCTUnwrap(Job(dictionary: ["Label": "com.example.helper", "Program": "/Library/PrivilegedHelperTools/com.example.helper",
                                                 "ProgramArguments": ["helper"], "KeepAlive": ["SuccessfulExit": false], "RunAtLoad": true],
                                    plist: "/x.plist", scope: .system))
        XCTAssertEqual(job.program, "/Library/PrivilegedHelperTools/com.example.helper")
        XCTAssertNil(job.appBundle)
        XCTAssertEqual(job.when, "at startup, kept running")
    }

    func testScriptsAreTheTarget() throws {
        let job = try XCTUnwrap(Job(dictionary: ["Label": "local.backup", "ProgramArguments": ["/bin/zsh", "-l", "/Users/me/bin/backup.sh"],
                                                 "StartCalendarInterval": ["Hour": 3]], plist: "/x.plist", scope: .user))
        XCTAssertEqual(job.program, "/bin/zsh")
        XCTAssertEqual(job.target, "/Users/me/bin/backup.sh")
        XCTAssertEqual(job.when, "on a schedule")
    }

    func testOpenLaunchesTheApp() throws {
        let job = try XCTUnwrap(Job(dictionary: ["Label": "org.example.dl", "ProgramArguments": ["/usr/bin/open", "-a", "/Applications/Example.app/Contents/MacOS/example", "--args", "--hidden"],
                                                 "RunAtLoad": true], plist: "/x.plist", scope: .user))
        XCTAssertEqual(job.target, "/Applications/Example.app/Contents/MacOS/example")
        XCTAssertEqual(job.appBundle, "/Applications/Example.app")
        XCTAssertEqual(job.launcher, "open")
        let byName = try XCTUnwrap(Job(dictionary: ["Label": "a", "ProgramArguments": ["/usr/bin/open", "-a", "Example"]], plist: "/x.plist", scope: .user))
        XCTAssertNil(byName.target, "an app named, not located: nothing to check")
        let bundle = try XCTUnwrap(Job(dictionary: ["Label": "b", "ProgramArguments": ["/usr/bin/open", "/Applications/Example.app"]], plist: "/x.plist", scope: .user))
        XCTAssertEqual(bundle.appBundle, "/Applications/Example.app")
    }

    func testAssociatedBundleIdentifiersAndDisabled() throws {
        let one = try XCTUnwrap(Job(dictionary: ["Label": "a", "Program": "/bin/true", "AssociatedBundleIdentifiers": "com.example.app", "Disabled": true],
                                    plist: "/x.plist", scope: .user))
        XCTAssertEqual(one.associatedBundleIDs, ["com.example.app"])
        XCTAssertTrue(one.disabledInPlist)
        XCTAssertEqual(one.when, "on demand")
        let many = try XCTUnwrap(Job(dictionary: ["Label": "b", "Program": "/bin/true", "AssociatedBundleIdentifiers": ["x.y.z", "x.y.w"]], plist: "/x.plist", scope: .user))
        XCTAssertEqual(many.associatedBundleIDs, ["x.y.z", "x.y.w"])
        XCTAssertNil(Job(dictionary: ["Program": "/bin/true"], plist: "/x.plist", scope: .user), "a job needs a label")
    }

    func testIntervalsInWords() {
        XCTAssertEqual(Job.every(86400), "daily")
        XCTAssertEqual(Job.every(172800), "every 2 days")
        XCTAssertEqual(Job.every(3600), "hourly")
        XCTAssertEqual(Job.every(7200), "every 2 h")
        XCTAssertEqual(Job.every(300), "every 5 min")
        XCTAssertEqual(Job.every(45), "every 45 s")
    }
}

final class SignatureTests: XCTestCase {
    func testAppleProgram() {
        XCTAssertEqual(Signature.of("/usr/bin/true"), .apple)
    }

    func testScriptIsUnsigned() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ghosts-\(UUID().uuidString).sh")
        try Data("#!/bin/sh\necho hi\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(Signature.of(url.path), .unsigned)
    }

    func testDeveloperNames() {
        XCTAssertEqual(Signature.developer(from: "Developer ID Application: Example Inc. (AB12CD34EF)"), "Example Inc.")
        XCTAssertEqual(Signature.developer(from: "Apple Development: Jane Doe (ZZZZZZZZZZ)"), "Jane Doe")
        XCTAssertEqual(Signature.developer(from: "Software Signing"), "Apple")
        XCTAssertEqual(Signature.developer(from: "macOS Software Signing"), "Apple")
        XCTAssertEqual(Signature.developer(from: "Apple Mac OS Application Signing"), "App Store")
    }
}

final class LaunchdTests: XCTestCase {
    func testParsesList() {
        let jobs = Launchd.parseList("PID\tStatus\tLabel\n-\t0\tcom.example.idle\n4242\t0\tcom.example.busy\n")
        XCTAssertEqual(jobs.count, 2)
        XCTAssertEqual(jobs["com.example.busy"], .some(4242))
        XCTAssertEqual(jobs["com.example.idle"], .some(nil))
    }

    func testParsesDisabledInBothFormats() {
        let text = "\tdisabled services = {\n\t\t\"com.a\" => disabled\n\t\t\"com.b\" => enabled\n\t\t\"com.c\" => true\n\t\t\"com.d\" => false\n\t}\n"
        XCTAssertEqual(Launchd.parseDisabled(text), ["com.a", "com.c"])
    }

    func testParsesPrint() {
        XCTAssertEqual(Launchd.parsePrint("system/com.x = {\n\tstate = running\n\tpid = 1171\n}"), .running(pid: 1171))
        XCTAssertEqual(Launchd.parsePrint("system/com.x = {\n\tstate = not running\n}"), .loaded)
        XCTAssertNil(Launchd.parsePrint("Could not find service \"com.x\" in domain for system"))
    }

    func testStateUsesTheRightDomain() throws {
        let launchd = Launchd(userJobs: ["com.run": 7, "com.idle": nil], disabledUser: ["com.off"])
        func job(_ label: String, _ scope: Job.Scope = .user) throws -> Job {
            try XCTUnwrap(Job(dictionary: ["Label": label, "Program": "/bin/true"], plist: "/x.plist", scope: scope))
        }
        XCTAssertEqual(launchd.state(of: try job("com.run")), .running(pid: 7))
        XCTAssertEqual(launchd.state(of: try job("com.idle", .allUsers)), .loaded)
        XCTAssertEqual(launchd.state(of: try job("com.off")), .disabled)
        XCTAssertEqual(launchd.state(of: try job("com.unknown")), .notLoaded)
    }
}

final class InventoryTests: XCTestCase {
    /// A scanner over made-up files: `files` exist, `apps` maps bundle IDs to installed apps.
    func scanner(files: Set<String>, apps: [String: String] = [:]) -> Inventory {
        // Only the made-up files and real system files (under /usr and /System) exist.
        let exists: @Sendable (String) -> Bool = { path in
            if files.contains(path) { return true }
            let system = path.hasPrefix("/usr/") || path.hasPrefix("/System/")
            return system && FileManager.default.fileExists(atPath: path)
        }
        return Inventory(folders: [], locateApp: { apps[$0] }, state: { _ in .notLoaded }, fileExists: exists)
    }

    func job(_ d: [String: Any]) throws -> Job {
        try XCTUnwrap(Job(dictionary: d, plist: "/x.plist", scope: .user))
    }

    func testAppDeleted() throws {
        let f = scanner(files: []).assess(try job(["Label": "com.gone.agent", "Program": "/Applications/Gone.app/Contents/MacOS/agent"]))
        XCTAssertEqual(f.problems, [.appGone("Gone")])
        XCTAssertEqual(f.app, "Gone")
        XCTAssertTrue(f.isLeftover)
    }

    func testOpenedAppDeleted() throws {
        let f = scanner(files: []).assess(try job(["Label": "org.example.dl", "ProgramArguments": ["/usr/bin/open", "-a", "/Applications/Example.app/Contents/MacOS/example"]]))
        XCTAssertEqual(f.problems, [.appGone("Example")])
        XCTAssertNil(f.signature, "never open's own signature")
    }

    func testOpenedAppIsChecked() throws {
        let f = scanner(files: []).assess(try job(["Label": "local.calc", "ProgramArguments": ["/usr/bin/open", "-a", "/System/Applications/Calculator.app"]]))
        XCTAssertEqual(f.app, "Calculator")
        XCTAssertEqual(f.signature, .apple)
        XCTAssertEqual(f.problems, [])
    }

    func testScriptDeleted() throws {
        let f = scanner(files: []).assess(try job(["Label": "local.sync", "ProgramArguments": ["/bin/sh", "/Users/me/old/sync.sh"]]))
        XCTAssertEqual(f.problems, [.missing("/Users/me/old/sync.sh")])
        XCTAssertNil(f.signature, "a script has no signature of its own")
    }

    func testAssociatedAppNotInstalled() throws {
        let f = scanner(files: []).assess(try job(["Label": "com.x.helper", "Program": "/usr/bin/true", "AssociatedBundleIdentifiers": ["com.x.app"]]))
        XCTAssertEqual(f.problems, [.appGone("com.x.app")])
    }

    func testHealthyJobWithItsApp() throws {
        let s = scanner(files: [], apps: ["com.example.app": "/Applications/Example.app"])
        let f = s.assess(try job(["Label": "com.example.app.helper", "Program": "/usr/bin/true"]))
        XCTAssertEqual(f.problems, [])
        XCTAssertEqual(f.signature, .apple)
        XCTAssertEqual(f.app, "Example", "found from the label's bundle ID prefix")
        XCTAssertFalse(f.isLeftover)
    }

    func testUnsignedProgram() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ghosts-tool-\(UUID().uuidString)")
        try Data("#!/bin/sh\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let f = scanner(files: [url.path]).assess(try job(["Label": "local.tool", "Program": url.path]))
        XCTAssertEqual(f.problems, [.unsigned])
        XCTAssertFalse(f.isLeftover)
    }

    func testReadsAFolderOfPlists() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ghosts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let plist = try PropertyListSerialization.data(fromPropertyList: ["Label": "com.b", "Program": "/usr/bin/true"], format: .xml, options: 0)
        try plist.write(to: folder.appendingPathComponent("com.b.plist"))
        try PropertyListSerialization.data(fromPropertyList: ["Label": "com.a", "Program": "/usr/bin/true"], format: .binary, options: 0)
            .write(to: folder.appendingPathComponent("com.a.plist"))
        try Data("not a plist".utf8).write(to: folder.appendingPathComponent("broken.plist"))
        try Data().write(to: folder.appendingPathComponent("notes.txt"))
        let s = Inventory(folders: [(folder.path, .user)], locateApp: { _ in nil }, state: { _ in .notLoaded })
        XCTAssertEqual(s.jobs().map(\.label), ["com.a", "com.b"])
        XCTAssertEqual(s.scan().map(\.signature), [.apple, .apple])
    }

    /// The Mac running the tests: every job found has a label and a state.
    func testThisMac() {
        let findings = Inventory.standard().scan()
        XCTAssertTrue(findings.allSatisfy { !$0.job.label.isEmpty })
    }
}

final class ExampleTests: XCTestCase {
    /// The jobs in examples/LaunchAgents, as the README shows them.
    func testExamples() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../examples/LaunchAgents").standardized.path
        let inventory = Inventory(folders: [(folder, .user)], locateApp: { _ in nil }, state: { _ in .notLoaded })
        let findings = inventory.scan()
        XCTAssertEqual(findings.map(\.job.label), ["com.acme.updater", "com.example.vpn.helper", "local.backup", "local.clipboard", "local.photos-import"])
        XCTAssertEqual(findings.map(\.isLeftover), [true, true, true, false, false])
        XCTAssertEqual(findings[3].signature, .apple, "TextEdit, opened with open")
    }
}
