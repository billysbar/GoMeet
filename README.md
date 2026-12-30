# GoMeet

A tiny macOS menu bar app for **today's meetings**. Click the bell, pick a time, type a title, press Enter. By default GoMeet alerts you **10 minutes** and **2 minutes** before each meeting (the first alert can be 5, 10, 15 or 30 minutes, the final one 1, 2 or 3). There's no Dock icon, no calendar sync, and no other days: at midnight the list starts fresh.

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/meetings.png" width="300" alt="Today's meetings: a started meeting greyed out; hovering shows edit, delete and the full title"><br><b>Today</b> · edit, delete and full title on hover</td>
    <td align="center"><img src="docs/screenshots/add.png" width="300" alt="Adding a meeting at 02:15, which is saved as 14:15 because the morning time has passed"><br><b>Add</b> · a past morning time means the afternoon</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/settings.png" width="300" alt="Settings: first and final alert, ring length and sound, launch at login, test ring"><br><b>Settings</b></td>
    <td align="center" valign="top"><img src="docs/screenshots/ring.png" width="300" alt="Ringing panel for the final alert, with a Silence button"><br><b>Final alert</b> · sounds for 15s, stays open until closed</td>
  </tr>
</table>

## Features

- **Add:** set the time (defaults to the next half hour), type a title, then press Enter or **+**. Times follow your Mac's 12- or 24-hour setting. A morning time that has already passed is taken as the afternoon, so at 11:00, 2:40 means 14:40.
- **Edit:** double-click a meeting, or hover over it and click ✎. Enter or ✓ saves; Esc or ✕ cancels.
- **Delete:** hover over a meeting and click 🗑. Deleting is permanent; there's no history.
- **Alerts** (defaults):
  - **First alert, 10 minutes before:** a notification that plays the ring sound once. While GoMeet is running, the floating panel also shows, and closes itself after 15 seconds.
  - **Final alert, 2 minutes before:** a notification, and while GoMeet is running it also rings for 15 seconds. You get a repeating sound, a floating panel and a ringing menu bar icon. **Silence**, in the panel or at the top of the popover, stops the sound and closes the panel. If you don't press it, the sound still stops by itself, but the panel and icon stay until you press **Close**, even after the meeting has started.
  - The notifications still arrive if GoMeet has quit.
- **Settings** (⚙ or ⌘, in the popover): turn each alert on or off and choose its time. For the first alert you can choose how long its panel shows (15 seconds by default; it's only shown while GoMeet is running) and turn its sound off. For the final alert you can turn ringing on or off and choose how long it rings and which sound it uses. Settings also has Launch at login, **Test ring** and **Restore defaults**. An alert whose time has already passed is skipped, so a meeting added 5 minutes before it starts gets only the 2-minute alert. Meetings that have started are greyed out, then drop off the list 15 minutes after they start.
- **Launch at login:** in Settings. Use it from the `/Applications` copy.

## Requirements

- macOS 15 or later
- To build it: Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Install with Homebrew

```sh
brew install --cask billysbar/tap/GoMeet
```

Then open **GoMeet** from `/Applications`, and allow notifications when macOS asks. GoMeet isn't signed with a paid Apple Developer ID, so macOS would normally block it. The cask clears the download (quarantine) flag from `GoMeet.app`, and from nothing else, so it opens without the steps below.

If you already have GoMeet in `/Applications`, Homebrew won't replace it. Quit GoMeet and move the old copy to the Trash first. Your meetings and settings are kept.

**Update:**

```sh
brew update && brew upgrade --cask gomeet
```

The signature changes with each version, so after an update macOS may ask again for notifications, and you may need to switch **Launch at login** off and on in Settings.

**Uninstall:** switch off **Launch at login** first, then run one of these:

```sh
brew uninstall --cask gomeet         # removes the app, keeps your meetings
brew uninstall --cask --zap gomeet   # also removes ~/Library/Application Support/GoMeet
```

## Install manually

Download `GoMeet-<version>.zip` from the [latest release](https://github.com/billysbar/GoMeet/releases/latest), and check it against the `.sha256` file if you like (`shasum -a 256 -c GoMeet-<version>.zip.sha256`). Safari unzips downloads automatically and moves the zip to the Trash, so the check needs the zip: restore it from the Trash, or turn off Safari → Settings → General → "Open 'safe' files after downloading" before downloading. Unzip it and drag **GoMeet** into `/Applications`.

GoMeet isn't signed with a paid Apple Developer ID, so macOS blocks it the first time. Either:

- Open it once (double-click, or right-click → Open). When macOS refuses, go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**; or
- run `xattr -dr com.apple.quarantine /Applications/GoMeet.app` in Terminal, then open it.

Because the signature is ad-hoc, it changes with each version. After an update, macOS may ask again for notifications, and you may need to switch **Launch at login** off and on. The app has no network access, and the source here is what's built. Prefer to build it yourself? Use the section below.

To update, quit GoMeet and replace the copy in `/Applications` with the new one. To uninstall, switch off **Launch at login**, quit GoMeet and move it to the Trash. Your meetings stay in `~/Library/Application Support/GoMeet` until you delete that folder.

## Install or update (from source)

```sh
scripts/install.sh            # test, build Release, install to /Applications, launch
scripts/install.sh --skip-tests
```

On first launch, allow notifications when macOS asks. If you said no, GoMeet shows a notice with a link to System Settings → Notifications.

Builds are ad-hoc signed by default, so every install has a new signature and macOS may ask again for notifications or launch at login. To keep them, set `DEVELOPMENT_TEAM` in `project.yml` once.

**Focus / Do Not Disturb** can hide the notifications (add GoMeet to the Focus's allowed apps to let them through), but not GoMeet's panel or the ringing. The ringing plays at your Mac's volume, so muting the Mac mutes it.

## Releasing

`scripts/release.sh` builds the universal, ad-hoc signed `dist/GoMeet-<version>.zip` and its SHA-256, and a matching Homebrew cask, `dist/gomeet.rb`. It needs a clean tree and HEAD tagged `v<MARKETING_VERSION>`. It publishes nothing: it prints the `gh release create` command, then the steps to copy the cask to [the tap](https://github.com/billysbar/homebrew-tap) once the release is published.

## Development

```sh
xcodegen generate                       # creates GoMeet.xcodeproj (gitignored)
open GoMeet.xcodeproj                   # then ⌘R to run, ⌘U to test
# or from the command line:
xcodebuild -scheme GoMeet -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build test
```

```
GoMeet/
  GoMeetApp.swift          app entry: MenuBarExtra + AppModel (day rollover, wiring)
  LoginItem.swift          launch at login (SMAppService)
  Alerts/                  MeetingAlerts (local notifications), AlertRinger (panels, ringing)
  Model/                   Meeting, MeetingPersistence, MeetingStore, AlertSettings, AlertPlan (pure logic)
  Views/                   PopoverView, MeetingRowView, SettingsView, TimeEntryField, RingView, Theme
GoMeetTests/               Swift Testing; compiles Model/ directly, no app host
scripts/install.sh         build + install
scripts/make-icon.swift    draws the app icon (original artwork, no SF Symbols)
```

The app icon lives in `GoMeet/Assets.xcassets/AppIcon.appiconset` and is generated by a script. To change it, edit `scripts/make-icon.swift`, run `swift scripts/make-icon.swift`, then run `scripts/install.sh`.

## Data and privacy

- Meetings are stored locally in `~/Library/Application Support/GoMeet/meetings.json`. Debug builds use `meetings-debug.json`. Nothing leaves your Mac.
- Meetings from earlier days are removed from the file at launch and at midnight.
- Writes are atomic. If the file is corrupt, it's moved aside as `meetings.corrupt-<timestamp>.json` (it contains meeting titles, so copies older than 30 days are deleted at launch). If the file can't be read, GoMeet won't save until that's fixed.

## License

[MIT](LICENSE) © 2026 Alan Dodson.

---

<h3 align="center">More apps by the same developer</h3>

<div align="center">

| App | What it is |
| :-- | :-- |
| ✅ [**GoTodo**](https://github.com/billysbar/GoTodo) | A fast to-do list in the macOS menu bar · open source |
| 🔔 **GoMeet** *(this app)* | Today's meetings in the menu bar, with alerts before each one · open source |
| 📷 [**GoPhotoSort**](https://github.com/billysbar/GoPhotoSort) | A command-line tool for macOS and Linux that sorts photos and videos into folders by location and date · open source |
| 🔖 [**GoLLuM**](https://github.com/billysbar/GoLLuM) | A terminal tool that shows which Claude Code and Copilot CLI sessions need you, and where you were in each · open source |
| 🚦 [**GoNoGo**](https://usegonogo.com/) | A free Chrome and Edge extension that flags hotel listings that allow pets · closed source |

</div>
