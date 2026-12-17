# Mishti, a desktop companion for macOS

`./build.sh --install` builds and installs `~/Applications/Mishti.app` (needs only the Command Line Tools).
`./test.sh` runs the logic tests.

**⌘A** calls or hides her (change it under leaf icon → Call/Hide Shortcut). **⌃⌥M** opens the chat.

| File | What it does |
|---|---|
| `Sources/Character.swift` | Her 3D model, colours and rig, all made in code |
| `Sources/Sculpt.swift` | Turns shape formulas into smooth meshes |
| `Sources/Face.swift` | Eyes, mouth and moods |
| `Sources/Pet.swift` | Behaviour: walking, jumping, hiding, peeking, spoken lines |
| `Sources/World.swift` | Finds other apps' windows (position only) |
| `Sources/Brain.swift` | Her personality prompt and the AI options |
| `Sources/ClaudeSession.swift` | Keeps Claude running during a chat and streams replies |
| `Sources/Memory.swift` | Facts, reminders, recent chat |
| `Sources/Panels.swift` | Speech bubble and chat bar |

Memory is stored in `~/Library/Application Support/Mishti/memory.json`.
With the Claude brain, each message sends the chat text, her saved memory and the name of the open app to Claude.
To remove her: quit, then delete the app and that folder.
