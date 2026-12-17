# Mishti 🌱

**A tiny 3D companion who lives on your Mac desktop.** She walks along the tops of your windows, hides behind them, falls asleep when you're away, and talks back. She's a little deadpan and secretly caring, and she remembers things and reminds you about them.

![Mishti's eight moods: neutral, happy, annoyed, surprised, sleepy, smug, walking and sad](docs/poses.jpg)

Mishti is a native macOS app written in Swift. Her whole body (hair, clothes, face and moods) is built in code, so there are no 3D model files, images or game engines. The app is about 1,500 lines with no dependencies.

---

## What she does

- **Lives on your windows.** She walks on the desktop floor and jumps up onto app windows. If you move a window she rides along, and if you close it she falls. She peeks out from behind windows that cover her.
- **Reacts to you.** Drag her around and she complains. Rub the cursor over her head and she likes it. Point at a window's close button and she warns you off. Leave the Mac alone and she falls asleep.
- **Chats.** Press **⌃⌥M** (or click her) and type. Replies stream in word by word, usually within about a second. She replies in English, Hindi or Hinglish, whichever you use.
- **Remembers.** She keeps short facts you tell her ("I have a viva on Friday") and uses them later.
- **Reminds you.** Say "remind me to call mom at 7" and she'll come out at 7 to tell you, even if she was hidden.
- **Appears and disappears with one shortcut.** Press **⌘A** to call her: she pops up near your cursor with the chat open. Press it again to hide her. While hidden she uses almost no CPU.

## Requirements

- macOS 14 Sonoma or later (Apple silicon or Intel)
- Apple's Command Line Tools for the Swift compiler: `xcode-select --install`. You don't need full Xcode.
- **For AI chat, one of:**
  - [Claude Code](https://claude.com/claude-code), installed and logged in. She uses your existing Claude login, so you don't need an API key.
  - Apple Intelligence switched on (macOS 26 or later), to chat fully on-device.
  - Neither. She still works in **No AI** mode, with simple replies and reminders.

## Install

```bash
git clone https://github.com/saxena03lakshya-cmd/mishti-desktop-companion.git
cd mishti-desktop-companion
./build.sh --install
open ~/Applications/Mishti.app
```

A leaf 🌱 appears in your menu bar and Mishti drops onto your screen. She needs no special permissions: no Accessibility, Screen Recording or microphone access.

> **Heads-up about ⌘A:** while Mishti is running, ⌘A calls or hides her in **every** app, so it stops doing *Select All*. If you'd rather keep Select All, open 🌱 → **Call/Hide Shortcut** and pick **⇧⌘A** or **⌃⌥A** instead.

## Using her

| Do this | What happens |
|---|---|
| **⌘A** | Calls her with the chat open, or hides her |
| **⌃⌥M** or click her | Opens the chat |
| **Return** / **Esc** | Sends your message / closes the chat |
| Drag her | Picks her up (she'll complain) |
| Rub the cursor over her head | Pets her |

The 🌱 menu-bar icon has the rest:

- **Call / Hide Mishti**, **Talk to Mishti**
- **What She Remembers…**: shows her saved facts and reminders, with a **Forget Everything** button
- **Size**: Small, Medium or Large
- **Call/Hide Shortcut**: ⌘A, ⇧⌘A or ⌃⌥A
- **Brain**: Automatic, On this Mac only (Apple Intelligence), Claude, or No AI. **Use Less of My Claude Plan** switches to a smaller model that's a bit slower to start.
- **Quiet Mode**: she stops making unprompted comments
- **Open at Login**

## Privacy

- Her memory (facts, reminders and the last 30 chat messages) is kept only on your Mac, in `~/Library/Application Support/Mishti/memory.json`, which only your user can read.
- **Claude brain:** each message you send goes to Claude along with her saved facts, the recent chat, and the *name* of the app in front (for example "Safari"). Nothing else is sent: no screenshots, no window contents, no files.
- **Apple Intelligence** and **No AI** modes never leave your Mac.
- To see where windows are, she reads only their position and size. She can't read what's inside them, which is why she needs no Screen Recording permission.

## Uninstall

Quit her from 🌱 → **Quit Mishti**, then:

```bash
rm -rf ~/Applications/Mishti.app "$HOME/Library/Application Support/Mishti"
```

## How it works

| File | What it does |
|---|---|
| [`Sources/Character.swift`](Sources/Character.swift) | Her 3D body, colours, hair and rig, plus how poses become motion |
| [`Sources/Sculpt.swift`](Sources/Sculpt.swift) | Turns shape formulas (signed distance fields) into smooth meshes |
| [`Sources/Face.swift`](Sources/Face.swift) | Draws her eyes, blinks and mouth for each mood |
| [`Sources/Pet.swift`](Sources/Pet.swift) | Her behaviour: walking, jumping, hiding, peeking, sleeping, chatting, showing up and leaving |
| [`Sources/World.swift`](Sources/World.swift) | Finds where other apps' windows are (position only) |
| [`Sources/Brain.swift`](Sources/Brain.swift) | Her personality and the AI options (Claude, Apple Intelligence, offline) |
| [`Sources/ClaudeSession.swift`](Sources/ClaudeSession.swift) | Keeps one Claude session warm during a chat and streams the reply |
| [`Sources/Memory.swift`](Sources/Memory.swift) | Facts, reminders and recent chat, saved to disk |
| [`Sources/Panels.swift`](Sources/Panels.swift) | The transparent window she lives in, the speech bubble and the chat bar |
| [`Sources/App.swift`](Sources/App.swift) | Menu-bar icon, shortcuts, reminder timer |

A few details that make it work:

- **Sculpted in code.** Her shapes are blended mathematical surfaces, turned into meshes when the app starts (about 1.5 s). The hair is made of tapered curved strands, and her face is a live-drawn texture, so blinks and moods cost almost nothing.
- **Light on the battery.** She draws at 30 fps and reuses face images she's already drawn. Her thinking slows down when nothing is happening. She uses about 6% of one core while visible and about 0.4% while hidden.
- **Fast replies.** When you open the chat, a single `claude` process starts in the background, with extended thinking and extra tools switched off. Your message goes into a process that's already running, and the reply is shown as it streams in.
- **No permissions.** Window positions come from `CGWindowListCopyWindowInfo` and shortcuts from Carbon `RegisterEventHotKey`, and neither needs a permission prompt.

## Development

```bash
./build.sh            # build into build/Mishti.app
./build.sh --install  # build and copy to ~/Applications
./test.sh             # logic tests (needs Claude Code; sends a few short test messages and uses a temporary memory file)
./snapshot.sh         # re-render docs/poses.jpg without opening a window
```

To change her look, edit the colours and shapes in `Sources/Character.swift`, then run `./snapshot.sh` to see the result. Her personality is the `persona` prompt in `Sources/Brain.swift`.

## Credits

Mishti is an original character, inspired by the idea of AI desktop companions. Built with Swift, SceneKit and [Claude](https://claude.com).
