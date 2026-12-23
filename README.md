# Habiti

Habiti: a simple, elegant habit tracker for iOS and iPadOS 27.

Everything is built on GitHub Actions, so no Mac is needed. The behaviour is defined in the
Habiti Functional Specification (v1.12 at M4a polish); requirement IDs such as DAY-01 in the code and tests refer
to it.

## What's in the repository

| Path | What it is |
| --- | --- |
| `project.yml` | The project description. [XcodeGen](https://github.com/yonaskolb/XcodeGen) turns it into `Habiti.xcodeproj` on the build machine, so the Xcode project file is never edited or committed. |
| `Habiti/` | The SwiftUI app. |
| `HabitiWidgets/` | The Home Screen and Lock Screen widgets. They only show what the app wrote for them. |
| `Shared/` | Code that the app and the widgets both use. |
| `Config/` | The App Group that lets the app and the widgets share a folder. |
| `HabitiCore/` | A Swift package with the schedule and streak rules (spec section 3). Plain Swift, so its tests also run on Linux. |
| `HabitiTests/` | Tests of the stored data (upgrades, import and undo, Holiday mode, export, backup and restore, Shortcuts actions), run on the iOS Simulator. |
| `HabitiUITests/` | Tests that use the app like a person would and save screenshots, run on the iOS Simulator. |
| `scripts/` | Small helper scripts used by the workflows, and `make_sounds.py`, which makes the feedback sounds and haptic patterns in `Habiti/Feedback/Sounds` (run `python3 scripts/make_sounds.py`; it needs NumPy). `make_icons.py` draws the app icon in each accent colour (run `python3 scripts/make_icons.py Habiti/Assets.xcassets`; it needs Pillow). |
| `.github/workflows/` | The three build workflows (below). |
| `docs/` | Guides, including how to install a build on an iPhone from Windows. |

## Workflows

| Workflow | Runs | Does |
| --- | --- | --- |
| **Core tests** | Every push and pull request (Linux) | Runs the HabitiCore unit tests in about a minute. |
| **Test** | Pushes to `main`, pull requests, or by hand (macOS, `xcode-27` runner) | Builds the app and tests it on the iOS Simulator. Pushes and pull requests get a quick check: the data tests, and one test that opens the app. The full set of screen tests is started by hand, once, before a pull request is merged. Pick **iPad** as the device, with `HabitiUITests/PadTests` as the only test, to check the iPad layouts. |
| **Sideload** | By hand, or a tag such as `m0-side1` (macOS) | Builds `Habiti-unsigned.ipa` for installing with Sideloadly. It leaves the widgets out, because a free Apple ID can't sign them. |

None of them needs an Apple account. The Beta (TestFlight) workflow comes after enrolment in the
Apple Developer Program.

To run a workflow by hand: open the **Actions** tab on GitHub, pick the workflow on the left,
press **Run workflow**, keep the branch as `main` and press the green **Run workflow** button.

## Installing on an iPhone or iPad

See [docs/sideloading.md](docs/sideloading.md).

## Running the core tests yourself

You don't need to, because GitHub runs them on every push. If you want to on Windows, install
Swift from swift.org (or use WSL), then:

```
cd HabitiCore
swift test
```
