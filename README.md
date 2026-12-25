<p align="center">
  <img src="assets/notchly-icon.svg" width="160" alt="Notchly icon: a dark rounded square with a glossy blue face and two eyes">
</p>

<h1 align="center">Notchly</h1>

Notchly turns the MacBook notch into a live, Dynamic Island–style surface. It shows what's playing, your calendar, a file shelf, a clothesline for screenshots and copied text, system notices, and what your AI coding agents are doing, and it expands smoothly when you hover over it.

Notchly is a personal, open-source project. It is free and not for sale.

## Demo

⚠️ **Flashing lights:** near the end, an album's animated artwork flickers quickly.

https://github.com/user-attachments/assets/82c9cf7f-8297-4ce0-98eb-2db253fc0a71

**Recorded with LARP mode on.** That's what draws the lines of light around the notch. It's off by default: turn it on in Settings → General.

*Recorded with sample data: the agents, events, files and repositories are made up, and the lock and face scan are simulated.*

### Without LARP mode

This is how Notchly looks out of the box: volume, brightness, charging, Caps Lock, copy, low battery and downloads, with no lights.

<p align="center"><img src="assets/demo/without-larp-mode.webp" width="800" alt="The notch showing volume, brightness, charging, Caps Lock, copy, low battery and download notices without LARP mode"></p>

### Settings

<p align="center"><img src="assets/demo/settings.webp" width="600" alt="A tour of the Settings window: General, Activities, Clothesline, Dictation, Lock Screen and Agents"></p>

## Features

### The notch
- **Smooth open and close.** Hover over the notch and it swells, then opens into a panel. The spring timings were measured frame by frame from reference videos. Content fades out before the shape moves and fades back in as it settles.
- **Live activity wings.** While music plays or an agent works, small "wings" appear on both sides of the closed notch.
- **Areas.** The open notch has separate areas for Music, Calendar, Shelf, Agents and GitHub. Switch between them with the icons on either side of the notch, or swipe sideways with two fingers.
- **Opens where the action is.** Hovering opens the area of whatever is live in the wings: the agent while it works, otherwise the music, otherwise the last area you picked.
- **Stays put.** The notch stays fixed over the physical notch when you switch desktops, enter full screen, or lock and unlock your Mac.
- **Glass bottom.** On macOS 26 the bottom of the open notch can use clear Liquid Glass.
- **Haptics.** A light trackpad tap when the pointer reaches the notch or you drag a file to it.
- **Welcome.** The first time Notchly opens, the notch grows into a card, a flash of light runs around its outline and "hello" writes itself from left to right in handwriting, with a pastel gradient. It plays alone: music, agents and notices wait until it folds back, and then they come in. It never repeats on later launches; turn it off, or off and on again to see it once more, in Settings → General.
- **LARP mode.** Look like a 10x dev while your agents do the work: notices, levels and agent activity are drawn with lines of light around the notch. Off, the notch shows everything Dynamic Island–style, without lights. It's in Settings → General.

### Music
- Shows what's playing in **Apple Music** and **Spotify**. Other sources, such as videos in a browser, are ignored.
- Album artwork, title, artist, a progress bar you can drag with the time played and left, play/pause, next and previous.
- The **···** button shows shuffle, repeat and **Open app**. The device button picks where the sound plays (speakers, headphones, a display).
- Optional high-resolution artwork (2000 × 2000) from the iTunes Search API, cached on disk.
- The album cover sits in the left wing. If an agent is active while music plays, the cover moves to a separate bubble on the left, and stays there after it finishes until you open the notch to see it. In LARP mode, while the agent works, the same light as the notch goes around the bubble. Click the bubble to open Music.
- An accent color taken from the artwork tints the visualizer in the wings.
- **Song changes.** When a new song starts, the notch grows for a moment with its title and artist. With LARP mode on, a flash in the album's color crosses the outline from the side where the artwork appears.

### Calendar
- The selected day on the left (weekday, date and week number) with its events as colored cards and its reminders, and the month grid on the right.
- Click a day to see its agenda. Swipe sideways over the month grid (or use the arrows that appear on hover) to change month, and click the month name to go back to today. Swiping anywhere else changes area.
- **+** creates a one-hour event on the selected day and opens it in Calendar; the expand button opens Calendar.
- A **Join** button for Zoom, Google Meet, Microsoft Teams, Webex and FaceTime links.
- Check a reminder's circle to complete it. macOS asks for access to Reminders the first time you see the calendar.
- Option to hide all-day events.

### GitHub
- Your contribution graph for the last year, with the total and how many you've made today.
- Hover over a day to see its date and count, and click it to open that day on GitHub.
- Below it, the repositories with the latest pushes (yours, your organizations' and the ones you collaborate on): the last commit, how long ago it was and, only when there's something to show, its checks, open issues, pull requests, stars and latest release. Click a row to open the repository, or a badge to go straight to it.
- It uses the [GitHub CLI](https://cli.github.com) (`gh`) and the account you're signed in to there. The area is on by default only if `gh` is installed.

### Shelf
- Drag files, links or text to the notch to keep them for later.
- Drag them back out, open them, show them in Finder, copy them, or send them with AirDrop.
- Drop zones light up in the accent color while you drag over them, and a long row fades out at its edges as you scroll.

### Clothesline
- Your screenshots, copied text and copied links hang on a line, newest first.
- Two styles, in Settings → Clothesline → Style: **Steel Wire**, a column of framed prints on a wire that slides in from the right edge of the screen (push the pointer against the right edge, in the top half, to bring it out), and **Tendedero**, which recreates the look of [Tendedero](https://github.com/alejandrobujan/tendedero): a thin line across the screen just under the menu bar, with the cards in glass frames held by aluminium clips. Rest the pointer in the menu bar beside the notch (not on it) to bring the line down; click the menu bar or move away to put it back.
- Only the 5 newest cards hang at once (or as many as fit); the rest wait and come out one by one as a spot frees up.
- Click a card to copy it, drag it into any app, or right-click for more. Frames are white in Light and graphite in Dark, or follow macOS.
- Optionally keeps screenshots off the Desktop: they're saved in Notchly's folder without the floating thumbnail, and macOS goes back to its old location when you turn it off or quit Notchly.
- Passwords and text from other devices are left out. Pick what hangs, and clear saved text, in Settings → Clothesline.

### Notices (LARP mode on)
- Caps Lock, copy, paste (⌘V), a tap on Shift and mute show an icon and one word beside the notch. Both are made of the same light that runs along its outline, and each side lights up as the flash passes it: a sweep and back for copy (the other way for paste), a split from the center for Shift, two flashes for Caps Lock, and for mute the bottom edge lights up and gathers to the center until it goes out. A copied or pasted image shows its thumbnail.
- Volume, brightness and charging draw a line of colored light along the notch; with charging, a green line fills up to the charge.
- Typing capitals doesn't count as a Shift tap. Paste and Shift need Accessibility; each notice has its switch in Settings → General.

### Notices and downloads (LARP mode off)
- Charging, Low Power Mode, Caps Lock and copy widen the notch slightly into a compact capsule: an icon on one side and a ring, On/Off or a check on the other. Volume, brightness and the keyboard light grow it down with a bar like macOS's.
- While something downloads to your **Downloads** folder, the capsule shows an arrow and a progress ring. When it's done, it grows into a card with the file's thumbnail, name and size.
- The progress comes from the same system progress Finder shows, which browsers publish for their downloads. macOS asks for access to the Downloads folder to recognize the finished file. Turn it off in Settings → General.
- With **Replace the macOS popup** (needs Accessibility), Notchly handles the volume and brightness keys itself, so macOS doesn't show its own popup on top.

### Activities
- **Battery.** When the battery drops below your threshold (20 % by default, 5–50 % in Settings → Activities), the notch grows into a card ("Battery Low 20 %", with a pulsing battery) or a compact capsule ("Low Battery · 20 %"), with an optional sound. It warns you again at 10 %, and also if the battery is already low when Notchly opens. When your Mac reaches 100 % on the charger, a card (the battery, then a MagSafe light turning from orange to green) or the capsule says it's fully charged. They look and move like DynamicNotch: the notch itself grows with its springs and the content blurs in from the notch. Like screen recording and the hotspot, they only show with LARP mode off; with LARP mode on, low battery shows in the wings with its light, as before.
- **Screen recording.** While something records or shares your screen (⇧⌘5, QuickTime, OBS, a video call), the notch grows a little with a red dot, alone or with the time it has been recording. It wins over music and agents. Only with LARP mode off.
- **Personal Hotspot.** While your Mac uses your iPhone's hotspot, the notch grows with the hotspot icon, alone, with "On." or with the iPhone's battery, when there's no music or agent to show. Only with LARP mode off.
- **Headphones.** When AirPods, Beats or other Bluetooth headphones connect, the notch grows for 5 seconds with the headphones and their battery: compact (the battery as a percentage or a ring) or detailed ("Connected", the name and a battery ring). AirPods and Beats show the picture macOS itself has of your model and color, read from your Mac (Notchly ships none of Apple's images); other headphones show an SF Symbol. Shows with LARP mode on or off.

### Dictation

- Hold the right ⌘ key (or the right ⌥), talk, and let go: Notchly types what you said where your cursor is, in any app. While you talk, a small flame of dots in the notch moves with your voice. With LARP mode on, a rainbow light also swells under the notch as you speak. Pressing another key while you hold it cancels, so shortcuts keep working.
- It runs on your Mac with **Parakeet Ultra**, in 25 European languages. The model is about 630 MB and is downloaded once, from Settings → Dictation.
- A short double tick tells you it's listening. You can turn it off.
- If something goes wrong, the notch says so: it can't use the microphone, the dictation failed, or it heard you but got no words.
- Tell it the words it should get right, like names or programming terms.
- Off by default. It needs the Microphone and Accessibility permissions.

### Sounds
- **Mechanical keyboard.** A click for every key you press, in any app, on key down and on key up like a real switch. Five sound packs in the Mechvibes format: Cherry MX Blue, Brown and Red, Creamy and EG Oreo. It needs Input Monitoring; Notchly only listens to which key was pressed, and never records or stores what you type. The sound engine rebuilds itself when the audio output changes (for example, when you put on AirPods).
- **Level click.** A soft notch, like a lamp dimmer, each time the volume or brightness light moves (LARP mode).
- **Quiet when locked.** Nothing plays while your Mac is locked or the display is asleep, and the brightness macOS raises by itself when you open the lid doesn't click.

### Lock screen
- While music is playing, locking your Mac shows the artwork full screen with playback controls. The art, animated or static, is shown whole as a square as tall as the screen, and continues to the sides as a mirror image that gets blurrier toward the edges. With animated artwork, the sides move with the video.
- **Animated artwork.** The looping video Apple Music has for some albums plays on the lock screen (needs high-resolution artwork).
- **Lyrics.** Synced lyrics in a column on the right, highlighting the line (and word) being sung, like Apple Music. They come from [LRCLIB](https://lrclib.net); not every song has them.
- Press a key or click to shrink it to a mini player and get to the login field. The artwork shrinks into the mini player, and grows back when you click it. With lyrics shown, the artwork, clock and player move to the left to make room for them.
- The next lock starts the way you left it with a click, full screen or mini player (shrinking it by typing doesn't count). Lyrics are always off until you turn them on.
- The mini player sits on real Liquid Glass that bends the wallpaper behind it. Pick its style in Settings → Lock Screen: Liquid, Clear, Lens, Frosted, Milky or Smoked.
- **Face ID.** Set it up in Settings → Lock Screen: your Mac password (checked, then kept in your login keychain) and your face, looking at the camera while you move your head. On the lock screen, a **Face ID** button hangs just below the notch (with the full-screen artwork, it's in the bottom-left corner instead, so it doesn't cover the clock); it never starts on its own. Tap it and the notch shows the scan, like DynamicNotch: it grows down with a big Face ID face (Expanded), or keeps a lock the whole time you're locked that grows a face while it scans (Compact in Lock). The face looks around while it scans, closes into a spinning circle and a check when it recognizes you, or dims and shakes when it doesn't. If the camera sees your face, and you blink (you can turn that off), Notchly types your password. With two faces in front of the camera it recognizes no one, it checks that your Mac is still locked before typing, and three failed tries hide the button until the next lock.
- This isn't the iPhone's Face ID. Your Mac's camera has no depth sensor, and macOS doesn't give apps secure face recognition, so it compares Vision's image feature prints of your face. Someone who looks a lot like you, or a video of you, might get in. Typing the password needs Accessibility.

### AI agents
Notchly shows what your coding agents are doing, live, without leaving what you're working on.

- **Supported agents:** Claude Code, Codex, Cursor, GitHub Copilot CLI, OpenCode and Oh My Pi (OMP). See each agent's section below for what it can do in the notch: all of them show their steps and tell you when they finish, and the ones whose hooks allow it also ask for permission and show their questions in the notch.
- **In the wings:** the agent's icon and three bouncing dots while it works. With several agents from the same provider, a small bubble beside the notch shows how many (yellow if one needs you). With agents from different providers, the left wing shows one provider logo at a time and switches to the next every two seconds. If an agent needs you, its logo stays. The right wing shows a spinning ring with colored segments and the session count in the center.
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
- **Questions from the notch.** When Claude Code asks you something (its multiple-choice questions), the notch grows into a card with the question and its options. Click one to answer, or **Something else…** to type your own answer right there (↩ sends it, esc goes back). With several questions they come one at a time, and questions that take several answers have checkboxes and a **Submit** button. **Terminal** sends the question back to the terminal.
- **Several sessions.** The notch sticks with the agent it's showing while it keeps working, and switches when another one needs you. Tap the **+N** badge to see every session and pick one.
- **Provider details.** Tap a provider in the limits of the agents area and the open notch grows to show everything about it: the 5-hour and weekly limits with their bars, the last 30 days (tokens, cache reads counted apart, best day, longest conversation and streaks), a chart of tokens per day and which projects they went to today, this week or this month.
- **Usage limit warnings.** Even with the notch closed, Notchly warns you once per limit window when Claude Code or Codex passes 80% and 90% of its 5-hour limit, and again when it runs out. When a limit that ran out resets, it tells you right away that the agent is back, with a green check. The notch grows into a card with what's left and when it resets; with LARP mode on, light in the agent's color runs around it (two alarm flashes when it's out). Turn it off in Settings → Agents → Usage.

## Requirements

- A Mac with a notch, running **macOS 14** or later. On screens without a notch, Notchly draws a simulated one at the top center.
- macOS 26 for the Liquid Glass bottom.
- To build it: Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and CMake.

## Building

```sh
brew install xcodegen cmake       # once
git submodule update --init       # fetches mediaremote-adapter (music) and FluidAudio (dictation)
xcodegen                          # generates Notchly.xcodeproj from project.yml
open Notchly.xcodeproj            # then ⌘R
```

`Notchly.xcodeproj` is not in the repo; `project.yml` is the source. Run `xcodegen` again after adding files.

Notchly lives in the menu bar (the mascot icon), not in the Dock. Use it to open **Settings…** (⌘,) or **Quit Notchly** (⌘Q). You can hide the icon in Settings → General → **Show in menu bar**; right-click the notch for the same two options, or open Notchly again while it's running to get back to Settings.

## Connecting your agents

Open **Settings → Agents**. **Your agents** lists the ones installed on your Mac (Claude Code, Codex, Cursor, Copilot CLI, OpenCode and OMP): press **Connect** on each one you want in the notch, then start a new session in it. In Codex, also run `/hooks` and trust Notchly's hooks.

- Connect only adds Notchly's own hooks or extension. Everything else in the file, including its order and formatting, stays as it was.
- If the file already existed, a copy is kept next to it, ending in `.notchly-hooks-backup`.
- **Disconnect** removes only what belongs to Notchly, including hooks you added by hand. **Update** appears when something is missing or comes from another version.
- Nothing is connected until you press the button.

The rest of this section explains what gets added, in case you'd rather do it by hand.

Agents talk to Notchly through their hooks. The command hooks run a tiny helper, `notchly-hook`, which forwards the event to Notchly over a local socket. The helper is built with the app and copied to a fixed path every time Notchly starts:

```
~/Library/Application Support/com.notchly.Notchly/bin/notchly-hook
```

The helper never slows an agent down. It always exits successfully and quits immediately when Notchly isn't running. It prints nothing, except for the hooks that expect an answer: permission decisions and questions, Cursor's `beforeSubmitPrompt` and Cursor's decision hooks (which get `{}` when there is no answer).

### Claude Code

Add this entry to each of these events in `~/.claude/settings.json`: `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`, `Notification`, `Stop`, `StopFailure`, `Interrupt`, `SubagentStart`, `SubagentStop` and `SessionEnd`. Keep any hooks you already have. `SubagentStart` and `SubagentStop` let Notchly show the subagents a session launches (the `Agent` tool, each one possibly in its own worktree): they share the session's id, so without them they look like a single agent. The closed notch counts each subagent, and the session doesn't count as done while its background subagents are still working. `Interrupt` is what tells Notchly you stopped a response (esc): Claude Code doesn't send `Stop` then. Older versions without it fall back to the "waiting for your input" notification, about a minute later.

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

If Notchly isn't running, you choose **Terminal**, or you don't answer within about 5 minutes, the helper returns no decision and Claude Code asks in the terminal as usual. You can turn this off in Settings → Agents → Permissions and questions.

To answer Claude's questions from the notch, also add this entry to `PreToolUse`, with its own matcher. Like the permission entry, it isn't async:

```json
{
  "matcher": "AskUserQuestion",
  "hooks": [
    {
      "type": "command",
      "command": "\"$HOME/Library/Application Support/com.notchly.Notchly/bin/notchly-hook\" claude AskUserQuestion",
      "timeout": 130
    }
  ]
}
```

While the notch waits for your answer, the question doesn't appear in the terminal yet. If Notchly isn't running, you choose **Terminal**, or you don't answer within 2 minutes, the helper returns nothing and Claude Code asks in the terminal as usual.

### Cursor

Add one entry per event to `~/.cursor/hooks.json`, passing the event name as the second argument. Use these events: `sessionStart`, `sessionEnd`, `beforeSubmitPrompt`, `postToolUse`, `postToolUseFailure`, `afterFileEdit`, `afterAgentResponse` and `stop`.

```json
{
  "command": "\"$HOME/Library/Application Support/com.notchly.Notchly/bin/notchly-hook\" cursor stop",
  "timeout": 5
}
```

Details about Cursor:
- **Permission hooks are optional.** In `beforeShellExecution`, `beforeMCPExecution` and `preToolUse`, Cursor blocks the action if the hook doesn't answer correctly, so Notchly doesn't use them unless you add them. As a result, by default Cursor's steps appear once each tool has finished, and there is no "needs you" notification for Cursor. The helper never fails on these hooks: it prints whatever you answered in the notch or, with no answer (Notchly closed, timeout, Terminal), `{}`, which means "no decision" and leaves Cursor's own rules alone.
- **Permissions from the notch (optional).** Add `beforeShellExecution` (and `beforeMCPExecution`) with `cursor beforeShellExecution` as the arguments and a long `timeout`. Careful: Cursor fires this hook for **every** command, not only the ones that need permission, so the notch asks about all of them. Choose **Allow** or **Deny**; **Terminal** leaves it to Cursor.
- **Questions from the notch (optional).** A `preToolUse` entry for Cursor's question tool (`"matcher": "AskQuestion"`) with `cursor AskUserQuestion` as the arguments and `"timeout": 130`. Cursor can't take an answer back, so Notchly denies the tool and passes your answer as the reason. The tool's real name and fields are unverified (Cursor's hooks documentation wasn't reachable), so confirm them with a real question; `tools/simular-necesita.py cursor pregunta` shows the card with Cursor's format.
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

### GitHub Copilot CLI

Create `~/.copilot/hooks/notchly.json` with one entry per event, using the PascalCase names (Copilot then sends the same fields as Claude Code). Use these events: `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`, `Stop`, `SessionEnd`, `Notification` and `PermissionRequest`. Use the full path: `exec` + `args` runs the helper without a shell. `PermissionRequest` takes its own name as a second argument and a long timeout, because the helper waits for your answer:

```json
{
  "type": "command",
  "exec": "/Users/you/Library/Application Support/com.notchly.Notchly/bin/notchly-hook",
  "args": ["copilot", "PermissionRequest"],
  "timeoutSec": 300
}
```

The other entries look like this:

```json
{
  "version": 1,
  "hooks": {
    "Stop": [
      {
        "type": "command",
        "exec": "/Users/you/Library/Application Support/com.notchly.Notchly/bin/notchly-hook",
        "args": ["copilot"],
        "timeoutSec": 5
      }
    ]
  }
}
```

Restart the CLI session to load it. A few details about Copilot:
- **Permissions can be answered from the notch.** With `PermissionRequest`, the notch shows what Copilot wants to do and you choose **Allow**, **Deny** or **Terminal**, as with Claude Code. There is no "Always allow": Copilot doesn't suggest rules. If Notchly is closed, you don't answer in time or you choose Terminal, the helper prints nothing and Copilot asks in the terminal as usual.
- **Questions too.** Copilot's `ask_user` question (a form with choices, yes/no or free text) shows in the notch (add the entry below, without a `matcher`: Copilot skipped it when it had one, and Notchly ignores the tools that aren't questions). Copilot has no way to hand an answer back to that tool, so Notchly denies the tool and passes your answer as the reason, which reaches the model ("the user already answered: …"). The question appears in the transcript as a denied tool. Add this entry to `PreToolUse`, next to the one above:

```json
{
  "type": "command",
  "exec": "/Users/you/Library/Application Support/com.notchly.Notchly/bin/notchly-hook",
  "args": ["copilot", "AskUserQuestion"],
  "timeoutSec": 130
}
```

- **`Notification`** only announces `permission_prompt` and `elicitation_dialog`.
- **Only the CLI.** The Copilot agent inside VS Code and the cloud agent aren't detected. Copilot doesn't store its limits locally either, so it doesn't appear in the usage area.

### Codex

Codex has hooks with the same events and fields as Claude Code. Add this to `~/.codex/hooks.json` (keep the hooks you already have) for each of these events: `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Stop`, `SessionEnd` and `Interrupt`. The helper is the same, with `codex` as its first argument:

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "\"$HOME/Library/Application Support/com.notchly.Notchly/bin/notchly-hook\" codex",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
```

- **Permissions** from the notch: add `PermissionRequest` with `codex PermissionRequest` as the arguments and `"timeout": 300`. Codex answers like Claude Code (Allow / Deny / Terminal), and if no hook decides it uses its normal approval.
- **Questions** from the notch: add a `PreToolUse` entry with `"matcher": "^request_user_input$"`, `codex AskUserQuestion` as the arguments and `"timeout": 130`. As with Copilot, Codex can't take an answer back, so Notchly denies the tool and passes your answer as the reason.
- **Trust.** Codex only runs hooks you have reviewed: open `/hooks` in the CLI and trust the new ones. If you edit them later, you must trust them again.
- File edits arrive as `apply_patch`; Notchly shows the file and the lines the patch adds and removes.
- Codex doesn't announce a "waiting for you" without a permission or a question, so those two are what turn the notch yellow.

### OpenCode

Copy the [local plugin](https://opencode.ai/docs/plugins/) from the repository root or from `Notchly.app/Contents/Resources/assets/`:

```sh
mkdir -p ~/.config/opencode/plugins
cp assets/notchly-opencode.js ~/.config/opencode/plugins/
```

With Notchly running, start OpenCode and ask it to read a file. The notch shows OpenCode working, the current step and the result. Cancelling returns the indicator to idle. Answer questions and permission requests in OpenCode. The plugin sends activity directly to Notchly’s local socket, without changing `opencode.json`. To disconnect, remove `notchly-opencode.js` from the plugins folder and restart OpenCode.

### Oh My Pi (OMP)

With Notchly running, copy the bundled extension into OMP’s extensions directory. From the repository root, run:

```sh
mkdir -p ~/.omp/agent/extensions
cp assets/notchly-omp.ts ~/.omp/agent/extensions/
```

Start a new `omp` session and ask it to read a file. The notch shows OMP thinking, the file it reads and the end of the task. Cancelling a response returns the indicator to idle. Questions and approvals are answered in OMP. The extension sends activity directly to Notchly’s local socket and also ships in `Notchly.app/Contents/Resources/assets/`.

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
python3 tools/simular-necesita.py codex pregunta   # an agent that needs you: claude|codex|cursor|copilot, permiso|pregunta
```

## Settings

| Section | Options |
|---|---|
| General | Show in menu bar, glass bottom, notices (volume and brightness, Caps Lock, copy, paste, Shift, song changes, charging, downloads), welcome animation, haptic feedback, LARP mode and its click, notch glass style |
| Activities | Low battery (style, sound, threshold), full battery (style), screen recording (style), Personal Hotspot (style), headphones (style, battery) |
| Music | High-resolution artwork, artwork cache size and **Clear** |
| Calendar | Show calendar, hide all-day events |
| Shelf | Clear the shelf |
| Clothesline | On/off, style (steel wire or Tendedero), color, what hangs (screenshots, text, links), keep screenshots off the Desktop, clear saved items |
| Keyboard | Mechanical keyboard sounds, sound pack, Input Monitoring permission |
| Dictation | On/off, key to hold, sound, speech model, words to get right, Microphone and Accessibility permissions |
| Lock Screen | Artwork on the lock screen, lyrics, animated artwork and its cache, preview, Face ID (set up, delete, require a blink, style), mini player glass style |
| Agents | Which events open the notch (finished, needs you, failed), sound, working indicator, light effects, permissions from the notch, usage limit warnings, limits from your account, status line connection |
| GitHub | Show GitHub, account and **Refresh** |
| About | Version and credits |

## Privacy

Everything runs on your Mac:
- **Agent events** stay on a local Unix socket that only your user can access. Nothing is sent anywhere.
- **Calendar events and reminders** are read with EventKit, after you grant access. They're only changed when you press **+** or complete a reminder.
- **Keyboard sounds** only listen to which key was pressed to pick its sound. Nothing you type is recorded or stored.
- **Dictation** (off by default) turns on the microphone only while you hold the key. Your voice stays in memory, becomes text on your Mac and is discarded.
- **Face ID** (off until you set it up) keeps your password and your face's feature prints in your login keychain, encrypted with a key that never leaves this Mac's Secure Enclave, so a copy of the keychain is useless on another Mac. (Intel Macs without a T2 chip have no Secure Enclave: there, only the keychain's own encryption protects them.) The camera only turns on while you set it up or after you tap the Face ID button, and no image is saved.
- **Network requests** happen only for features you can turn off:
  - **High-resolution artwork** sends the song's title and artist to Apple's iTunes Search API (Settings → Music).
  - **Animated artwork** is downloaded from music.apple.com, which tells Apple what album is playing (Settings → Lock Screen).
  - **Lyrics** send the title, artist, album and length of the song to lrclib.net (Settings → Lock Screen).
  - **GitHub contributions and repositories** are requested by the GitHub CLI with your own session, only when you open that area and at most every 15 minutes. Notchly never sees your token; it keeps the last answer in its cache folder, readable only by your user (Settings → GitHub).
  - **The dictation model** is downloaded once from Hugging Face, when you press Download (Settings → Dictation).
  - **Limits from your account** (off by default) ask Anthropic or ChatGPT how much you've used, at most every 5 minutes (Settings → Agents → Usage).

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
├── Activities/   Music, Calendar, Shelf, Clothesline, Lock Screen, Agents and GitHub views
├── Services/     now playing, calendar, shelf and clothesline storage, GitHub, agent socket and sessions, usage, keyboard sounds, dictation
└── Settings/     settings window and preference keys
Packages/
└── SpeechModel/  the speech model for dictation, on top of FluidAudio
assets/           app icon, agent icons, fonts and sounds (copied into the app at build time)
tools/            hook helper, build scripts and the agent simulator
```

## Credits

### Code

Notchly uses code or techniques from these open-source projects, under their licenses:

- [boring.notch](https://github.com/TheBoredTeam/boring.notch) (GPL-3.0): the notch window, its shape and the private-Space technique that keeps it fixed.
- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause): now-playing information.
- [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) (MIT): the lock-screen window technique.
- [Atoll](https://github.com/Ebullioscopic/Atoll) (GPL-3.0): Liquid Glass that can see the lock screen.
- [DynamicNotch](https://github.com/jackson-storm/DynamicNotch) (GPL-3.0, jackson-storm): the battery, screen recording, hotspot, headphones and Face ID activities and their styles. Notchly adapts how it detects screen recording (the window server's screen-watcher notifications), the hotspot (CoreWLAN's last tether device and Sharing's hotspot battery) and the Face ID button on the lock screen that types your password. For headphones, Notchly shows the picture macOS has of each model instead of an SF Symbol, and reads the battery, model and color straight from IOBluetooth. Unlike DynamicNotch, Notchly's Face ID checks that the face is yours, and draws the Face ID animation instead of shipping Apple's videos.
- [Tendedero](https://github.com/alejandrobujan/tendedero) (MIT, © 2026 Alejandro Buján): the clothesline for screenshots and copied text, and how it keeps screenshots off the Desktop. The **Tendedero** style is adapted from its line: the rope drawn edge to edge, the glass frames, the aluminium clips, its measurements, and bringing the line down by resting the pointer in the middle of the menu bar, beside the notch. Thanks to Alejandro Buján for making it open source. License in [ThirdPartyLicenses/Tendedero-MIT.txt](ThirdPartyLicenses/Tendedero-MIT.txt).
- [Codenotch](https://github.com/vinzdg/codenotch) (MIT, © 2026 Vinz): the Settings window, adapted from its own: the dark panel, the sidebar, its measurements, colors, buttons and transitions. License in [ThirdPartyLicenses/Codenotch-MIT.txt](ThirdPartyLicenses/Codenotch-MIT.txt).
- [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache-2.0, Fluid Inference): runs the speech model for dictation. License in [ThirdPartyLicenses/FluidAudio-Apache-2.0.txt](ThirdPartyLicenses/FluidAudio-Apache-2.0.txt).

### Speech model

- [Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra) by Moondream, based on [Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) by NVIDIA, both [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), in the [Core ML version](https://huggingface.co/FluidInference/parakeet-ultra-coreml) by Fluid Inference. It isn't included in the app; it's downloaded from Hugging Face.

### Fonts

- [Playwrite US Trad](https://github.com/TypeTogether/Playwrite) (SIL Open Font License 1.1, © 2023 The Playwrite Project Authors): the handwriting of the welcome animation. License in [ThirdPartyLicenses/PlaywriteUSTrad-OFL.txt](ThirdPartyLicenses/PlaywriteUSTrad-OFL.txt).

### 3D models

- "AirPods 4" by [Falah3D](https://sketchfab.com/3dFalah) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), taken as `Notchly/Resources/AirPods/airpods-4.usdz` from [Liquid Notch](https://github.com/fellipegoncalvesleite/liquid-notch), unchanged.
- Studio lighting "Studio Small 08" from [Poly Haven](https://polyhaven.com) (CC0), `Notchly/Resources/AirPods/studio.hdr`.

### Sounds

- [Mechvibes](https://github.com/hainguyents13/mechvibes) (MIT): the Cherry MX Blue, Brown and Red ABS and EG Oreo keyboard packs, and their `config.json` format. License in [ThirdPartyLicenses/Mechvibes-MIT.txt](ThirdPartyLicenses/Mechvibes-MIT.txt).
- "Creamy By Davxno" by Davxno (MIT), published on [mechvibes.com](https://mechvibes.com). License in [ThirdPartyLicenses/Creamy-Davxno-MIT.txt](ThirdPartyLicenses/Creamy-Davxno-MIT.txt).

### Inspiration

These apps inspired parts of Notchly's design. No code was taken from them; Notchly only studied how they look and move:

- [Droppy](https://getdroppy.app): the notch animations (measured frame by frame), the music player and the agents card.
- [Glance](https://joinglance.app): the light burst when an agent finishes, the glowing outline of the notch and the dictation animation.
- Canopy: the lock-screen mini player and its glass.
- Alcove: the clear glass look that inspired Canopy's.
- [Coucou](https://github.com/Louis-CFM/coucou): connecting coding agents through hooks and answering their permission requests.

Notchly isn't affiliated with any of these apps or their developers.

Agent names and logos belong to their respective owners. Notchly only uses them to show which agent is running, and it isn't affiliated with any of them.

## License

[GPL-3.0](LICENSE)
