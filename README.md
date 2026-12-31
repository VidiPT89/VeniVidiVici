<p align="center"><img src="docs/icon.png" width="128" alt="VeniVidiVici logo: three pixel robots in front of a golden V, with laurels, stars and an open book"></p>

# 👾 VeniVidiVici

> A squad of pixel-art agents for your Mac, each one built for a single, very specific job, and connected to your Second Brain.

[![Report Bug](https://img.shields.io/badge/Report-Bug-red)](https://github.com/VidiPT89/VeniVidiVici/issues)
[![Request Feature](https://img.shields.io/badge/Request-Feature-blue)](https://github.com/VidiPT89/VeniVidiVici/issues)
[![macOS](https://img.shields.io/badge/macOS-14%2B-black)](https://github.com/VidiPT89/VeniVidiVici)

![The squad in light mode](docs/screenshots/squad-light.png)

| Introduction | Conversation |
|---|---|
| ![Introduction screen](docs/screenshots/splash.png) | ![A conversation with an agent](docs/screenshots/chat-dark.png) |

![The round table: three agents answer the same question and a fourth compares them](docs/screenshots/round-table.png)

## ✨ Features

- ✅ Create as many agents as you want, each with a name, a speciality and its own instructions
- ✅ Every agent is an animated pixel character: twelve characters, twelve body colours and twelve detail colours, or let **Surprise me** pick
- ✅ Characters blink, look around, walk on the spot while they think, talk while they answer and hop when they finish or when you hover
- ✅ Connected to your Second Brain (a folder of Markdown notes, such as an Obsidian vault), with access chosen per agent: none, read only, or read and write
- ✅ No Second Brain? The app creates a starter one in one click, or works without notes
- ✅ Tells you on the first screen when neither Claude Code nor Ollama is available
- ✅ Focus folders keep an agent inside the part of the vault that matters for its job: the other folders are closed to it
- ✅ Two engines per agent: Claude Code (uses the subscription you already have) or a local model through Ollama (free and offline)
- ✅ Live answers with Markdown, tables included, and a status line that shows the note the agent is reading or writing
- ✅ Several conversations per agent, with a searchable history that can be copied as Markdown
- ✅ Search (`⌘F`) across the conversations of every agent
- ✅ **Ask again** replaces the last answer with a new one, **Edit question** lets you put the last question in other words, and **Pass to…** hands an answer to another agent
- ✅ Round table: ask several agents the same question at once, read their answers side by side and have one agent compare them
- ✅ Every answer lists the notes it read and the notes it wrote; one click opens them in Obsidian
- ✅ A per-agent record of everything it wrote in the vault
- ✅ When an agent changes a note that already existed, a copy of the earlier version is kept for 30 days and can be restored with one click
- ✅ A badge on the Dock icon counts the agents with an answer you have not read yet
- ✅ Attach notes, text files, PDFs and pictures by dropping them on the conversation, or paste a copied screenshot
- ✅ Routines: an agent can do one thing by itself at a set time, every day or on the weekdays you choose, while the app is running, even with the window closed
- ✅ The squad in the menu bar: who is working, who has an answer waiting, and one click to open any agent
- ✅ Optional opening at login, notifications when an agent answers in the background, and a shortcut (`⌃⌥⌘V`) to bring the app to the front from anywhere
- ✅ Ollama agents find notes by meaning across the whole vault when an embedding model such as `bge-m3` is installed, even when the note shares no word with the question, and receive the passage of a long note that answers it
- ✅ Duplicate, export and import agents as files
- ✅ **Save to brain** files any answer in the vault's `inbox/`, never replacing an existing note
- ✅ Agents cannot run commands, browse the web, leave the vault, or touch its hidden folders, scripts and rules
- ✅ Seven ready-made specialists to start from: Interview Coach, Pattern Scout, Opportunity Radar, Content Spark, Daily Scribe, Rubber Duck and Proofreader
- ✅ Animated introduction, staggered cards, sliding navigation and reduced motion support
- ✅ English by default, with Portuguese (Portugal) in Settings
- ✅ Dark, light and system appearance
- ✅ Entirely local data, with no accounts, analytics or third-party dependencies; the only call home is the update check you start yourself

## 🛠️ Tech Stack

| Category | Technology |
|----------|------------|
| Language | Swift 5 |
| Interface | SwiftUI, Canvas, AppKit |
| Agents | Claude Code command line, Ollama HTTP API |
| Storage | JSON files in Application Support, UserDefaults |
| Build | XcodeGen, Xcode |
| Tests | XCTest |
| Platform | macOS 14 or later |

## 🚀 Quick Start

### Prerequisites

- macOS 14 or later
- To build from source: Xcode 15 or later, with command line tools selected, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- At least one engine:
  - [Claude Code](https://claude.com/claude-code), installed and signed in from the Terminal
  - [Ollama](https://ollama.com), running, with at least one chat model pulled

### Download

Get `VeniVidiVici.zip` from the [latest release](https://github.com/VidiPT89/VeniVidiVici/releases/latest), unzip it and move **VeniVidiVici** to the Applications folder.

The app is signed with a Developer ID and notarised by Apple, so it opens like any other app. Versions before 1.11.2 were not: macOS blocks those the first time, until you choose **Open Anyway** in **System Settings**, **Privacy & Security**.

### Build from source

```bash
git clone https://github.com/VidiPT89/VeniVidiVici.git
cd VeniVidiVici
scripts/install.sh
```

`scripts/install.sh` builds the app, installs it in `/Applications` (replacing an older copy) and opens it. To build without installing, run `scripts/build-app.sh` and open `build/VeniVidiVici.app`. Without a Developer ID certificate in the keychain the app gets an ad hoc local signature, good for the Mac that built it. `scripts/notarize.sh` builds the app signed with a Developer ID and has Apple notarise it, for other Macs; what it needs is written at the top of the script.

`scripts/archive-store.sh` archives the same code for the Mac App Store, signed with `Store/VeniVidiVici.entitlements`, which closes the app in a sandbox. Closed in it, the app cannot run a program installed elsewhere on the Mac, so it offers Ollama agents only, keeps its way into the Second Brain folder you choose, and leaves updates to the store.

For development, run `xcodegen generate` and open `VeniVidiVici.xcodeproj`.

## 📖 Usage

1. The app opens with a short introduction, then shows **Your squad**. Click anywhere to skip the introduction.
2. Open **Settings** (`⌘,`) to choose the language, the appearance and the folder of your Second Brain. A folder named `SecondBrain` on the Desktop, in Documents or in your home folder is found automatically. No Second Brain yet? The first screen offers to create a starter one for you (a few folders, a welcome note and an `AGENTS.md` with simple rules), to connect a folder you already have, or to use the agents without notes.
3. Press **New agent** (`⌘N`), or pick one of the specialists, then choose the character, the speciality, the engine and what the agent may do in your notes.
4. Click an agent to talk to it. `Return` sends the message and **Stop** interrupts an answer.
5. **New conversation** (`⇧⌘N`) starts over with the same agent and keeps the earlier ones in **History**. Right-click an agent to edit, duplicate, export, move up or down, or delete it.
6. Drop notes, text files, PDFs or pictures on a conversation, or use the paperclip, to hand them to the agent with your next message. With the message field active, `⌘V` attaches copied files or a copied picture, such as a screenshot. Up to five files; text is cut at 40,000 characters and pictures are scaled down. Ollama agents need a model with vision to see pictures.
7. In the agent editor, turn on **Routine** to have the agent run one instruction by itself, every day or only on the weekdays you choose. It runs in a conversation of its own, at that time or as soon as the app is opened later that day. Closing the window does not stop routines; quitting the app does. If the Second Brain folder is not there, as with an unplugged disk, routines that use the notes wait for it. In Settings, the menu bar icon can be turned off and the app can be set to open at login, so routines do not depend on you opening it. Settings also has notifications for answers that arrive while the app is not in front (clicking one opens that conversation) and the `⌃⌥⌘V` shortcut; both are off until you turn them on.
8. **Round table** (`⇧⌘R`) asks the agents you choose the same question. Each one answers in a conversation of its own, which **Open** continues. Busy agents sit that question out. Once two or more have answered, **Compare the answers with…** asks an agent of your choice where they agree, where they differ and what it recommends.
9. `⌘1` to `⌘9` jump to an agent and `⌘0` returns to the squad. Right-click a conversation in **History** to rename it or copy it as Markdown; the bin next to it deletes it, on a second press. What you were writing to an agent is still there when you come back to it. **Search** (`⌘F`) looks in what you asked and in what the agents answered, across the whole squad.
10. Under the last answer, **Ask again** replaces it with a new one, and **Edit question** puts your last question back in the message field, to change it and ask again; what was attached to it stays. Neither is offered when the answer wrote a note, and a question asked at the round table cannot be edited. **Pass to…** opens a new conversation with another agent, with the answer attached, so you can say what to do with it.
11. **Check for updates**, in Settings, asks GitHub whether a newer version was published. It only runs when you press it.

The first time an agent reads a vault that lives on the Desktop or in Documents, macOS asks whether VeniVidiVici may access that folder.

### What an agent can do in the Second Brain

| Access | Claude Code | Ollama |
|---|---|---|
| No access | Answers from its instructions only | Answers from its instructions only |
| Read only | Searches and reads notes on its own | The app hands over a passage of each of the five notes closest to the question: by meaning when an embedding model is installed, by shared words otherwise |
| Read and write | Also creates and updates notes, following the vault's own rules | Reads as above; **Save to brain** files an answer in `inbox/` |

When the vault has a `CLAUDE.md` or `AGENTS.md` at its root, agents with access receive it as the rules to follow.

With an embedding model installed in Ollama (`ollama pull bge-m3`), the first question to an Ollama agent starts reading every note once, to learn what each is about; the conversation shows how far it has gone. The reading goes on in the background, even if you stop the answer, and its progress is saved as it goes. A question waits up to 25 seconds for it and otherwise is answered from shared words meanwhile. After that only new and changed notes are read. Long notes are read in parts, up to ten of about 1,200 characters each, so the agent gets the part that answers and not just how the note begins. Vaults above 5,000 notes keep to shared words. How well meaning is matched depends on the embedding model and on the language of the notes. On a vault of 973 notes, mostly in Portuguese, with 160 test questions, `bge-m3` put the right note among the five handed over in 104, and `nomic-embed-text` in 59. With more than one embedding model installed, the app uses `bge-m3` when it is there; **Settings** shows which one is in use and lets you choose another. Changing the model reads the notes again, once.

### Safety

- Agents run without a shell, without web access and without connectors.
- Reading and writing are confined to the vault folder.
- Hidden files and folders (such as `.obsidian`, `.git` and any `.env`), wherever they are in the vault, cannot be read or changed. Scripts, configuration files and the vault's root rules are protected from changes.
- An agent with focus folders cannot read or change notes in the vault's other folders. Notes at the root of the vault stay readable.
- Agents are told never to delete, move or rename notes, and they have no tool to do so.
- Before an agent changes an existing note, the app copies it to its own folder. **Earlier version**, next to the note in the answer, shows that copy in the Finder or puts it back after you confirm; the version it replaces is kept as a copy too.
- Quitting the app stops any agent that is still working.
- Deleting an agent removes it and its conversations from the app. Notes stay untouched.
- An imported agent arrives with its routine off and reading only, even if its file asked to change notes: you decide after reading its instructions.
- Attached files are read by the app and handed over as text, or as a scaled-down copy for pictures. The agent gets no access to the place they came from.

### Where data is kept

What the app does with your data, in full: [PRIVACY.md](PRIVACY.md).

Agents and conversations are stored in `~/Library/Application Support/VeniVidiVici/`. Pictures attached to messages are in its `pictures` folder and leave with their conversation. What Ollama agents learned about the notes is in its `index` folder, as numbers only; it can be deleted at any time, and the app removes by itself what was not used for 60 days. Copies of changed notes are in its `backups` folder and are cleared after 30 days.

## 🧪 Testing

```bash
xcodegen generate
xcodebuild -project VeniVidiVici.xcodeproj -scheme VeniVidiVici test
```

The tests cover the pixel characters, the agent briefing, the limits given to each access level, the answer stream parsers, the vault search, its ordering by meaning and the saved index of notes, attachments and pictures, conversations and their history, search across agents, asking again, the round table, routines and their weekdays, export and import, files saved by earlier versions, the copies kept before a note is changed, Markdown tables, and the rule that saving never replaces a note.

## 📄 License

This project is licensed under the MIT License. See [LICENSE](LICENSE).

## 👨‍💻 Author

**David Arsénio Martins**

- 🌐 Website: [ividi.dev](https://ividi.dev/)
- 🐙 GitHub: [@VidiPT89](https://github.com/VidiPT89/)

## 🤝 Contributing

Contributions, issues and feature requests are welcome. Open an issue to discuss what you would like to change.

---

<p align="center">Developed by <a href="https://ividi.dev/">David Arsénio Martins</a>. If you like this project, give it a ⭐</p>
