# AstraGram Installer

A small Windows and Mac program that puts AstraGram on an iPhone with a free Apple ID and keeps its signature fresh.

- **Install.** Takes the newest release from GitHub, checks its sha256, signs it and installs it. The bundle ID and the
  App Group come out as `ph.telegra.Telegraph.<TEAM>` and `group.ph.telegra.Telegraph.<TEAM>`, the same as with AltStore,
  so installing over it with the same Apple ID keeps the chats. With another Apple ID the program stops and asks.
- **Renew.** With 5 days left it sends the iPhone a new provisioning profile (`src/renew.rs`). AstraGram is not
  reinstalled. The iPhone has to be reachable by cable or on the same Wi-Fi, and the computer has to be on.
  The cable is needed once, to trust the computer; installs and updates then work over Wi-Fi too.
- **Apple ID.** The password goes to Apple only, and into the system keychain when renewal is on (`src/secrets.rs`
  says why a Mac asks for it again after each update of the program). Nothing is sent to us.
  A volunteers' "anisette" server supplies the data that makes the computer look like a Mac. It never sees the Apple ID.

Signing in, signing and installing come from [isideload](https://github.com/nab138/isideload) and
[idevice](https://github.com/jkcoxson/idevice) (both MIT). When Apple changes its sign-in, update `isideload` first and
compare the client values in `src/account.rs` with [iloader](https://github.com/nab138/iloader)'s.

`vendor/isideload` is version 1.0.2 with one change: the sign-in gives this program's own name, and says it is Xcode only
if Apple answers -20970 to that. The tests of the change run with
`cargo test --manifest-path vendor/isideload/Cargo.toml identity`. Go back to the published crate when it works by itself.

The page speaks the site's languages, one file each in `ui/text/`. A new one also goes into `ui/index.html`, `src/words.rs`
and the `nsis` languages of `tauri.conf.json`. The privacy policy is in the same files: change it with whatever the program
stores or sends. `ui/license.txt` is a copy of `LICENSE`; `licenses.py` writes `ui/licenses.txt` after a change of libraries.

The files people get are built only by GitHub (`.github/workflows/installer.yml`), never on somebody's computer, and GitHub
signs where each came from. A run started by hand on `master`
with "publish" releases the version in `tauri.conf.json` with the text of `RELEASE.md`. One Mac build of
the two is enough. `from_run` publishes the files of an earlier run on `master` without building again.

`cargo test` runs the tests, `cargo tauri build` makes the `.dmg` or the `.exe` (for Mac add
`--target universal-apple-darwin`). The page in `ui/` has no build step. On
Windows the iPhone is seen only with iTunes installed.
