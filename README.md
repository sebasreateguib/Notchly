# Notchly

Notchly turns the MacBook notch into a live, Dynamic Island–style surface. It shows what's playing, your calendar, a file shelf, and what your AI coding agents are doing, and it expands smoothly when you hover over it.

Notchly is a personal, open-source project. It is free and not for sale.

## Features

### The notch
- **Smooth open and close.** Hover over the notch and it swells, then opens into a panel. The spring timings were measured frame by frame from reference videos. Content fades out before the shape moves and fades back in as it settles.
- **Live activity wings.** While music plays or an agent works, small "wings" appear on both sides of the closed notch.
- **Areas.** The open notch has separate areas for Music, Calendar, Shelf and Agents. Switch between them with the icons on either side of the notch, or swipe sideways with two fingers.
- **Opens where the action is.** Hovering opens the area of whatever is live in the wings: the agent while it works, otherwise the music, otherwise the last area you picked.
- **Stays put.** The notch stays fixed over the physical notch when you switch desktops, enter full screen, or lock and unlock your Mac.
- **Glass bottom.** On macOS 26 the bottom of the open notch can use clear Liquid Glass.
- **Haptics.** A light trackpad tap when the pointer reaches the notch.

### Music
- Shows what's playing in **Apple Music** and **Spotify**. Other sources, such as videos in a browser, are ignored.
- Album artwork, title, artist, a progress bar you can drag with the time played and left, play/pause, next and previous.
- The list button shows shuffle, repeat and **Open app**. The device button picks where the sound plays (speakers, headphones, a display).
- Optional high-resolution artwork (2000 × 2000) from the iTunes Search API, cached on disk.
- An accent color taken from the artwork tints the visualizer in the wings.

### Calendar
- The selected day on the left (weekday, date and week number) with its events as colored cards and its reminders, and the month grid on the right.
- Click a day to see its agenda. Swipe sideways over the month grid (or use the arrows that appear on hover) to change month, and click the month name to go back to today. Swiping anywhere else changes area.
- **+** creates a one-hour event on the selected day and opens it in Calendar; the expand button opens Calendar.
- A **Join** button for Zoom, Google Meet, Microsoft Teams, Webex and FaceTime links.
- Check a reminder's circle to complete it. macOS asks for access to Reminders the first time you see the calendar.
- Option to hide all-day events.

### Shelf
- Drag files, links or text to the notch to keep them for later.
- Drag them back out, open them, show them in Finder, copy them, or send them with AirDrop.

### Notices (Build mode on)
- Caps Lock, copy, paste (⌘V), a tap on Shift and mute send a dot of light up to the notch, which widens to say what happened (with the start of what you copied or pasted). Light then runs along its outline: a sweep and back for copy (the other way for paste), a split from the center for Shift, two flashes for Caps Lock and a faint line for mute.
- Typing capitals doesn't count as a Shift tap. Paste and Shift need Accessibility; each notice has its switch in Settings → General.

### Notices (Build mode on)
- Caps Lock, copy, paste (⌘V), a tap on Shift and mute show an icon and one word beside the notch while light runs along its outline: a sweep and back for copy (the other way for paste), a split from the center for Shift, two flashes for Caps Lock and a faint line for mute.
- Typing capitals doesn't count as a Shift tap. Paste and Shift need Accessibility; each notice has its switch in Settings → General.

### Notices and downloads (Build mode off)
- Charging, battery warnings, Caps Lock and copy widen the notch slightly into a compact capsule: an icon on one side and a ring, On/Off or a check on the other. Volume, brightness and the keyboard light grow it down with a bar like macOS's.
- While something downloads to your **Downloads** folder, the capsule shows an arrow and a progress ring. When it's done, it grows into a card with the file's thumbnail, name and size.
- The progress comes from the same system progress Finder shows, which browsers publish for their downloads. macOS asks for access to the Downloads folder to recognize the finished file. Turn it off in Settings → General.

### Lock screen
- While music is playing, locking your Mac shows the artwork full screen with playback controls. The art, animated or static, is shown whole as a square as tall as the screen, with its colors blending out to the sides.
- Press a key or click to shrink it to a mini player and get to the login field. The artwork shrinks into the mini player, and grows back when you click it. With lyrics shown, the artwork, clock and player move to the left to make room for them.
- The next lock starts the way you left it with a click, full screen or mini player (shrinking it by typing doesn't count). Lyrics are always off until you turn them on.
- The mini player sits on real Liquid Glass that bends the wallpaper behind it. Pick its style in Settings → Lock Screen: Liquid, Clear, Lens, Frosted, Milky or Smoked.

### AI agents
Notchly shows what your coding agents are doing, live, without leaving what you're working on.

- **Supported agents:** Claude Code and Cursor. The icons for Codex, OpenCode and Antigravity are already included for later.
- **In the wings:** the agent's icon and three bouncing dots while it works. With several agents from the same provider, a small bubble beside the notch shows how many (yellow if one needs you). With agents from different providers, Notchly's blue mascot takes the icon's place and a spinning ring takes the indicator's place, with one segment per agent in its color and the count inside. The mascot blinks while it rests, squints and looks around while they work, jumps when one needs you, and shows happy or crossed eyes when they finish or fail.
- **An animated Claude Code character.** It's drawn by hand from its parts (body, eyes, arms, legs) and animated at the display's refresh rate:

  | State | Animation |
  |---|---|
  | Idle | blinks now and then |
  | Thinking | looks left and right |
  | Reading | eyes scan across a line |
  | Editing | walks back and forth |
  | Running | walks in place |
  | Needs you | raises an arm and waves |
  | Done | celebrates: a spin, two jumps or a flipping hop |
  | Error | X eyes and a shake |

  Every few seconds it also does a little gesture like the one in Claude Code's welcome screen (jump, wink, sneeze, boop, peekaboo, drop, a quick look around), and it hops when you give it a task.

- **The Agents area** shows the project, git branch, task time and the latest steps ("Read README.md", "Edit NotchView.swift", "Run Build Notchly"). It also shows the file being edited with its `+N −M` line count.
- **Notifications.** When an agent finishes, fails, or needs your permission or an answer:
  - **Finished or failed:** the notch doesn't open by itself. The wings show the agent with a green check (or a red cross if it failed) until you open the notch, which then shows a summary of the agent's last message (lead sentence plus bullet points) and the steps, files and lines it changed.
  - **Needs you:** it stays open until you answer in the terminal.
  - Each notification has its own sound, and every type can be turned off in Settings.
- **Light effects.** While an agent works, a line of light traces the top edge of the screen and the outline of the notch, with a highlight running along it (pulsing yellow when the agent needs you). When it finishes, a ring of light in the agent's color bursts from under the notch and sweeps down off the screen while the outline stays lit for a moment (red if it failed).
- **Permissions from the notch.** When Claude Code asks for permission, the notch shows what it wants to do (the command, file, link or MCP tool) with **Allow**, **Always allow**, **Deny** and **Terminal** buttons. **Always allow** also saves the rule Claude Code suggests. **Terminal** hands the question back to the terminal as usual.
- **Several sessions.** The notch sticks with the agent it's showing while it keeps working, and switches when another one needs you. Tap the **+N** badge to see every session and pick one.

## Requirements

- A Mac with a notch, running **macOS 14** or later. On screens without a notch, Notchly draws a simulated one at the top center.
- macOS 26 for the Liquid Glass bottom.
- To build it: Xcode 16+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and CMake.

## Building

```sh
brew install xcodegen cmake       # once
git submodule update --init       # fetches mediaremote-adapter (music)
xcodegen                          # generates Notchly.xcodeproj from project.yml
open Notchly.xcodeproj            # then ⌘R
```

`Notchly.xcodeproj` is not in the repo; `project.yml` is the source. Run `xcodegen` again after adding files.

Notchly lives in the menu bar (the capsule icon), not in the Dock. Use it to open **Settings…** (⌘,) or **Quit Notchly** (⌘Q).

## Connecting your agents

Agents talk to Notchly through their hooks. Each hook runs a tiny helper, `notchly-hook`, which forwards the event to Notchly over a local socket. The helper is built with the app and copied to a fixed path every time Notchly starts:

```
~/Library/Application Support/com.notchly.Notchly/bin/notchly-hook
```

The helper never slows an agent down. It always exits successfully and quits immediately when Notchly isn't running. It prints nothing, except for the two hooks that expect an answer: a permission decision, and Cursor's `beforeSubmitPrompt`.

### Claude Code

Add this entry to each of these events in `~/.claude/settings.json`: `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`, `Notification`, `Stop`, `StopFailure` and `SessionEnd`. Keep any hooks you already have.

```json
{
  "hooks": [
    {
      "type": "command",
      "command": "\"$HOME/Library/Application Support/com.notchly.Notchly/bin/notchly-hook\" claude",
      "async": true
    }
  ]
}
```

`"async": true` lets Claude Code carry on without waiting for the hook.

To answer permission requests from the notch, also add this entry to `PermissionRequest`. It isn't async, because it waits for your answer:

```json
{
  "hooks": [
    {
      "type": "command",
      "command": "\"$HOME/Library/Application Support/com.notchly.Notchly/bin/notchly-hook\" claude PermissionRequest",
      "timeout": 300
    }
  ]
}
```

If Notchly isn't running, you choose **Terminal**, or you don't answer within about 5 minutes, the helper returns no decision and Claude Code asks in the terminal as usual. You can turn this off in Settings → Agents → Permissions.

### Cursor

Add one entry per event to `~/.cursor/hooks.json`, passing the event name as the second argument. Use these events: `sessionStart`, `sessionEnd`, `beforeSubmitPrompt`, `postToolUse`, `postToolUseFailure`, `afterFileEdit`, `afterAgentResponse` and `stop`.

```json
{
  "command": "\"$HOME/Library/Application Support/com.notchly.Notchly/bin/notchly-hook\" cursor stop",
  "timeout": 5
}
```

Two details about Cursor:
- **Permission hooks aren't used.** In `preToolUse`, `beforeShellExecution` and similar hooks, Cursor blocks the action if the hook doesn't answer correctly, so Notchly stays out of them. As a result, Cursor's steps appear once each tool has finished, and there is no "needs you" notification for Cursor.
- **`beforeSubmitPrompt` expects an answer.** The helper replies `{"continue":true}` right away, even when Notchly is closed.

#### Cursor CLI on the Grok agent

Newer versions of the Cursor CLI (`agent`) run on Grok's agent, which keeps its own hooks and may skip the ones in `~/.cursor` and `~/.claude` (`[compat.cursor]` and `[compat.claude]` in `~/.grok/config.toml`). Create `~/.grok/hooks/notchly.json` with one entry like this for each of these events: `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`, `Stop`, `StopFailure`, `StopCancelled`, `SessionEnd` and `Notification` (the latter with `"matcher": "permission_prompt"`). Use the full path: `args` runs the helper without a shell.

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "/Users/you/Library/Application Support/com.notchly.Notchly/bin/notchly-hook",
            "args": ["cursor"],
            "timeout": 5
          }
        ]
      }
    ]
  }
}
```

Restart the CLI session, or open `/hooks` and press `r`. Permissions are announced in the notch but answered in the terminal.

### Usage of your AI providers

The agents area of the open notch is always there. With sessions running it lists them (what you asked, the permission mode, what the agent is doing and for how long) with what is left of each provider's 5-hour and weekly limits underneath, and when each one resets; tap a session to follow its steps live and answer its permission requests. With no sessions it shows only the limits (and, for providers that don't store them locally, what you did this week). By default everything is read from files the providers already keep on disk: nothing is sent anywhere and no credentials are read.

| Provider | Limits (5 h, 7 d) | Activity |
|---|---|---|
| Claude Code | Saved by `notchly-hook statusline` (see below), or from your account if you turn that on | Tokens and sessions from `~/.claude/projects` |
| Codex | The latest `token_count` event in `~/.codex/sessions` (only in versions that record it), or from your account if you turn that on | Tokens and sessions from the same files |
| Cursor | Cursor doesn't store them locally | AI edits and conversations from `~/.cursor/ai-tracking` |

Claude Code only hands its limits to its status line. In **Settings → Agents → Usage**, **Connect** puts `notchly-hook statusline` in front of your current status line, which keeps working exactly as before. It only changes the `command` of `statusLine` in `~/.claude/settings.json`, keeps a copy as `settings.json.notchly-statusline-backup`, and **Disconnect** leaves the file as it was. To see the limits even when you've hit them and can't send messages (the status line only runs while Claude Code responds), turn on **Read Claude limits from your account** in the same section. It is **off by default**. When on, macOS asks to let Notchly read the sign-in Claude Code saved in your Keychain (`Claude Code-credentials`), and Notchly asks `api.anthropic.com/api/oauth/usage` how much you've used, at most every 5 minutes. It only reads: it never sends messages, never renews the token (if it expired, open Claude Code once) and doesn't store it. That endpoint isn't documented and may change; if it fails, Notchly falls back to the files above.

**Read Codex limits from your account** works the same way and is also **off by default**: Notchly reads the sign-in Codex saved in `~/.codex/auth.json` and asks `chatgpt.com/backend-api/wham/usage` what is left of your plan, at most every 5 minutes. Depending on your plan that is a 5-hour and a weekly window, or a single one (for example 30 days on the free plan). It only reads and never renews the token.

To connect the status line by hand, set the command to:

```
"$HOME/Library/Application Support/com.notchly.Notchly/bin/notchly-hook" statusline '<your current status line command>'
```

### Trying it without an agent

`tools/simular-agente.py` sends fake agent events to Notchly, so you can see the whole interface without running an agent:

```sh
python3 tools/simular-agente.py              # a full task, step by step
python3 tools/simular-agente.py --demo       # every state and animation, one by one
python3 tools/simular-agente.py --explosion  # the light burst when Claude Code and then Cursor finish
python3 tools/simular-agente.py --permiso    # asks for permission halfway through
python3 tools/simular-agente.py --permiso-notch  # waits for your answer in the notch
python3 tools/simular-agente.py --falla      # ends with an API error
python3 tools/simular-agente.py --cursor     # the same task, in Cursor's event format
```

## Settings

| Tab | Options |
|---|---|
| General | Glass bottom, downloads, haptic feedback |
| Music | High-resolution artwork, artwork cache size and **Clear** |
| Calendar | Show calendar, hide all-day events |
| Shelf | Clear the shelf |
| Lock Screen | Artwork on the lock screen, preview, mini player glass style |
| Agents | Which events open the notch (finished, needs you, failed), sound, light effects, permissions from the notch, working indicator |

## Privacy

Everything runs on your Mac:
- **Agent events** stay on a local Unix socket that only your user can access. Nothing is sent anywhere.
- **Calendar events and reminders** are read with EventKit, after you grant access. They're only changed when you press **+** or complete a reminder.
- **High-resolution artwork** is the only network request. It sends the song's title and artist to Apple's iTunes Search API. Turn it off in Settings → Music to keep everything offline.

## How it works

- **Window.** The notch is a fixed, transparent `NSPanel` above the menu bar. Only the SwiftUI shape inside it animates, never the window. It lives in a private Space so it doesn't slide with desktop transitions.
- **Music.** Notchly reads the now-playing info with [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), the approach that still works on macOS 15.4 and later.
- **Lock screen.** The lock-screen player uses a private SkyLight Space so it's visible on the lock screen. Its glass makes the system's backdrop layer sample from the window server, so it can see (and bend) the lock screen, a technique from Atoll.

Because it relies on private macOS APIs, Notchly can't be distributed through the Mac App Store, and a future macOS update could break parts of it.

```
Notchly/
├── App/          app entry point and menu bar item
├── Window/       notch panel, private Spaces, lock-screen window
├── Notch/        shape, animations, view model, wings
├── Activities/   Music, Calendar, Shelf, Lock Screen and Agents views
├── Services/     now playing, calendar, shelf storage, agent socket and sessions
└── Settings/     settings window and preference keys
assets/           agent icons (copied into the app at build time)
tools/            hook helper, build scripts and the agent simulator
```

## Credits

### Code

Notchly uses code or techniques from these open-source projects, under their licenses:

- [boring.notch](https://github.com/TheBoredTeam/boring.notch) (GPL-3.0): the notch window, its shape and the private-Space technique that keeps it fixed.
- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause): now-playing information.
- [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) (MIT): the lock-screen window technique.
- [Atoll](https://github.com/Ebullioscopic/Atoll) (GPL-3.0): Liquid Glass that can see the lock screen.
- [Tendedero](https://github.com/alejandrobujan/tendedero) (MIT, © 2026 Alejandro Buján): the clothesline for screenshots and copied text, and how it keeps screenshots off the Desktop. License in [ThirdPartyLicenses/Tendedero-MIT.txt](ThirdPartyLicenses/Tendedero-MIT.txt).

### Fonts

- [Playwrite US Trad](https://github.com/TypeTogether/Playwrite) (SIL Open Font License 1.1, © 2023 The Playwrite Project Authors): the handwriting of the welcome animation. License in [ThirdPartyLicenses/PlaywriteUSTrad-OFL.txt](ThirdPartyLicenses/PlaywriteUSTrad-OFL.txt).

### Inspiration

These apps inspired parts of Notchly's design. No code was taken from them; Notchly only studied how they look and move:

- [Droppy](https://getdroppy.app): the notch animations (measured frame by frame), the music player and the agents card.
- Glance: the light burst when an agent finishes and the glowing outline of the notch.
- Canopy: the lock-screen mini player and its glass.
- Alcove: the clear glass look that inspired Canopy's.
- [Coucou](https://github.com/Louis-CFM/coucou): connecting coding agents through hooks and answering their permission requests.

Notchly isn't affiliated with any of these apps or their developers.

Agent names and logos belong to their respective owners. Notchly only uses them to show which agent is running, and it isn't affiliated with any of them.

## License

[GPL-3.0](LICENSE)
