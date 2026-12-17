# Ghosts — what runs in the background on your Mac, and what deleted apps left behind

[![CI](https://github.com/monsefknk/Ghosts/actions/workflows/ci.yml/badge.svg)](https://github.com/monsefknk/Ghosts/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

When you drag an app to the Trash, its launch agents often stay behind. These are property lists in the LaunchAgents and LaunchDaemons folders. launchd keeps trying to start them at every login, on a timer, or forever, and fails each time because the program is gone.

Ghosts lists every launch agent and daemon outside `/System` and tells you, for each one:

- when it runs;
- whether it's running;
- which app it belongs to;
- who signed it.

It then points out the jobs whose app or script is gone, with the commands to remove them. Ghosts itself only reads: it never unloads, changes or deletes anything.

![ghosts on the example folder](screenshots/leftovers.png)

That run checks [the example folder](examples/LaunchAgents) in this repo. Its jobs aren't loaded into launchd, so all of them read "not loaded". On your own Mac, `ghosts` shows which jobs are running, with their process IDs.

<!-- GIF placeholder: ghosts on a Mac after uninstalling an app -->

## Features

- **Every job outside `/System`**, grouped by who it runs as:
  - `~/Library/LaunchAgents`: runs as you.
  - `/Library/LaunchAgents`: runs as whoever logs in.
  - `/Library/LaunchDaemons`: runs as root.
- **When it runs, in words:** at login or at startup, kept running, hourly, every 15 min, on a schedule, when files change, or on demand.
- **Whether it's running.** Ghosts shows the process ID while a job runs, and otherwise says whether it's waiting, not loaded or disabled. This comes from `launchctl`, without root.
- **Which app it belongs to.** Ghosts finds it from one of three sources:
  - the app bundle the program lives in;
  - the `AssociatedBundleIdentifiers` key (macOS 13 and later);
  - the job's label (`com.example.app.helper` belongs to the app `com.example.app`).
- **Who signed it:**
  - Apple, a named developer, ad-hoc or unsigned. Ghosts reads this with the Security framework.
  - Programs changed since they were signed are flagged.
  - For jobs that start through a launcher (`open`, a shell, `python3`), Ghosts checks the app or script being started, not the launcher.
- **Leftovers:** jobs whose app or script no longer exists. Ghosts prints the exact commands to unload each one and move it to the Trash, with `sudo` only where the file needs it.
- **`--leftovers`** shows only those jobs. **`--json`** is for scripts. **`--folder`** checks property lists copied from another Mac or a backup.
- **Exit status 1** when something is left behind, so a script or a CI job can check.

Ghosts checks what apps leave behind. To check an app before you trust it, see [Vet](https://github.com/monsefknk/Vet).

## Install

With [Homebrew](https://brew.sh):

```bash
brew install monsefknk/tap/ghosts
```

Or download `ghosts-macos-universal.tar.gz` from the [latest release](https://github.com/monsefknk/Ghosts/releases/latest), then:

```bash
tar -xzf ghosts-macos-universal.tar.gz
sudo mv ghosts /usr/local/bin/
```

If macOS refuses to run it (it isn't notarized), clear the download flag:

```bash
xattr -d com.apple.quarantine /usr/local/bin/ghosts
```

You can also [build from source](#build-from-source).

## Usage

```bash
ghosts                                # everything, grouped by who it runs as
ghosts --leftovers                    # only what deleted apps and scripts left behind
ghosts --json                         # for scripts
ghosts --folder ~/old-mac/LaunchAgents
```

For a leftover in your own folder, Ghosts prints two commands. The first unloads the job, if launchd has it loaded. The second moves its property list to the Trash:

```bash
launchctl bootout gui/501/com.acme.updater
mv ~/Library/LaunchAgents/com.acme.updater.plist ~/.Trash/
```

Jobs in `/Library` belong to every user or to the system. Moving their files needs `sudo`, and so does unloading a system daemon.

## How it works

| Reading | Where it comes from |
|---|---|
| Jobs | The property lists in `~/Library/LaunchAgents`, `/Library/LaunchAgents` and `/Library/LaunchDaemons` |
| When it runs | `RunAtLoad`, `KeepAlive`, `StartInterval`, `StartCalendarInterval`, `WatchPaths` and `QueueDirectories` |
| State | `launchctl list` for your session, `launchctl print system/<label>` for daemons, and `launchctl print-disabled` for both |
| App | The `.app` the program is in, `AssociatedBundleIdentifiers`, or the label, looked up with Launch Services |
| Signer | `SecStaticCode`. Apple's own code is recognised by the requirement `anchor apple`, not by certificate names |
| Leftover | The app, program or script the job starts no longer exists |

`swift test` runs 23 tests:

- job parsing, triggers and launchers (`open -a`, shells);
- signatures: an Apple binary, an unsigned script and certificate names;
- `launchctl` output in the formats old and new macOS versions print;
- the inventory, against made-up files and apps;
- the example folder;
- a sanity run on the Mac running the tests.

## Build from source

```bash
swift build -c release
sudo cp .build/release/ghosts /usr/local/bin/
```

Needs macOS 13 or later and Xcode 16 or later.

## Roadmap

- [ ] Login items registered with `SMAppService`, if macOS gets a way to read them without admin rights
- [ ] `ghosts remove <label>`, with a confirmation, instead of printed commands
- [x] A Homebrew tap: `brew install monsefknk/tap/ghosts`

## Known limitations

- **Login items aren't covered.** Apps can also register background items with `SMAppService` or as login items. macOS keeps those in a database only an admin can read; System Settings › General › Login Items lists them.
- **Apple's own jobs in `/System/Library` are skipped.** They're part of macOS and protected by System Integrity Protection.
- **The owning app is sometimes a guess.** When the app comes from the job's label, Ghosts never calls the job a leftover on that basis. It does so only when the file the job starts is gone.
- **Moved apps look deleted.** A job whose app was moved rather than deleted also shows as left behind. Check before you remove it.
- **Running state for `/Library/LaunchAgents` is your session's only.**
- **The release binary isn't notarized.** See [Install](#install) for the one-line fix.

## Contributing

Bug reports and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). If Ghosts misreads a job, attach its property list.

## License

MIT © Monsef Kounka
