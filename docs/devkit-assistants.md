# Making things with Claude or Codex

Claude and Codex can make skins, themes and plugins in Notepad4Mac DevKit. They read the guide, write the files, look at the result in the DevKit's
window, improve it, and pack it.

## Connect

1. Put Notepad4Mac DevKit into your Applications folder and open it.
2. Choose **DevKit > Connect Claude or Codex…** and click **Connect** beside Claude Code, Codex or Claude Desktop.
3. Start a new conversation there (Claude Desktop has to be quit and opened again) and ask, for example:
   - “Make a Notepad4Mac theme with the colours of a rainy evening.”
   - “Make a Notepad4Mac skin that looks like an old terminal, with a small computer in the corner.”
   - “Make a Notepad4Mac plugin that sorts the lines of a document.”

By hand, in Terminal:

```
claude mcp add --scope user notepad4mac-devkit -- '/Applications/Notepad4Mac DevKit.app/Contents/MacOS/Notepad4Mac DevKit' --mcp
codex mcp add notepad4mac-devkit -- '/Applications/Notepad4Mac DevKit.app/Contents/MacOS/Notepad4Mac DevKit' --mcp
```

Any other app that can start local MCP servers works as well: **Copy Settings** in the same window gives the usual entry.

## What they can do

| Tool | What it does |
|---|---|
| `read_guide` | Reads the guide for skins, themes or plugins |
| `create_project` | Makes a new folder with a small, working start, or a copy of a bundled skin |
| `list_files`, `read_file`, `write_file`, `remove_file` | Work on the project's files; what is removed goes to the Trash |
| `draw_picture` | Draws pixel art |
| `check_project` | Lists everything Notepad4Mac would refuse, ignore or correct |
| `preview_project` | Opens the project in the DevKit and takes a picture of the window; can also run a plugin's command |
| `pack_project` | Makes the `.npsz` or `.n4mplugin` |

## What stays yours

- **Plugins ask first.** A plugin is a program. The DevKit shows what it asks for and runs it only if you say so, and asks again when it wants more. After a
  no, only you can open it again (**DevKit > Open…**).
- **Nothing is installed.** They cannot write into your everyday Notepad4Mac. You install the finished file yourself: a skin with **View > Skins > Install Skin…**, a theme or
  plugin with **Plugins > Install Plugin…**.
- **Unsaved work is safe.** If you have unsaved changes in the DevKit, they are told to wait.
- **What goes to the internet:** the DevKit itself sends nothing. What Claude or Codex read through it, pictures of the preview included, goes to their service like the
  rest of your conversation.

## If something does not work

- **“Uses another copy”** in the window: the DevKit was moved or updated somewhere else. Click **Reconnect**.
- **The preview waits:** look at the DevKit's window. A question is probably open there.
- **To remove it:** click **Disconnect** in the same window.
