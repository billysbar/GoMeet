# GoMeet

A tiny macOS menu bar app for **today's meetings**. Click the bell, pick a time, type a title, press Enter. GoMeet sends a notification **10 minutes** and **2 minutes** before each meeting. There's no Dock icon, no calendar sync, and no other days: at midnight the list starts fresh.

## Features

- **Add:** set the time (defaults to the next half hour), type a title, then press Enter or **+**.
- **Edit:** double-click a meeting, or hover over it and click ✎. Enter or ✓ saves; Esc or ✕ cancels.
- **Delete:** hover over a meeting and click 🗑. Deleting is permanent; there's no history.
- **Alerts** (defaults):
  - **First alert, 10 minutes before:** a notification with one sound.
  - **Final alert, 2 minutes before:** a notification, and while GoMeet is running it also rings for 15 seconds. You get a repeating sound, a floating panel and a ringing menu bar icon. **Silence**, in the panel or at the top of the popover, stops it sooner.
  - The notifications still arrive if GoMeet has quit.
- **Settings** (⚙ or ⌘, in the popover): turn each alert on or off and choose its time. For the first alert you can turn its sound off. For the final alert you can turn ringing on or off and choose how long it rings and which sound it uses. Settings also has Launch at login, **Test ring** and **Restore defaults**. An alert whose time has already passed is skipped, so a meeting added 5 minutes before it starts gets only the 2-minute alert. Meetings that have started are greyed out, then drop off the list 15 minutes after they start.
- **Launch at login:** in Settings. Use it from the `/Applications` copy.

## Requirements

- macOS 15 or later
- To build it: Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Install or update

```sh
scripts/install.sh            # test, build Release, install to /Applications, launch
scripts/install.sh --skip-tests
```

On first launch, allow notifications when macOS asks. If you said no, GoMeet shows a notice with a link to System Settings → Notifications.

**Focus / Do Not Disturb** can hide the notifications (add GoMeet to the Focus's allowed apps to let them through), but not the ringing. The ringing plays at your Mac's volume, so muting the Mac mutes it.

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
  Alerts/MeetingAlerts.swift   schedules local notifications
  Model/                   Meeting, MeetingPersistence, MeetingStore, AlertPlan (pure logic)
  Views/                   PopoverView, MeetingRowView, Theme
GoMeetTests/               Swift Testing; compiles Model/ directly, no app host
scripts/install.sh         build + install
```

## Data and privacy

- Meetings are stored locally in `~/Library/Application Support/GoMeet/meetings.json`. Debug builds use `meetings-debug.json`. Nothing leaves your Mac.
- Meetings from earlier days are removed from the file at launch and at midnight.
- Writes are atomic. If the file is corrupt, it's moved aside as `meetings.corrupt-<timestamp>.json`. If the file can't be read, GoMeet won't save until that's fixed.
