# Connecting Claude and Codex to the DevKit: design

The owner asked for: a local MCP connection in Notepad4Mac DevKit, so that people can connect Claude and Codex and these make a plugin, theme or skin
properly; then a signed release of both apps, each for Apple Silicon and Intel. Everything below is the builder's call, with its reason.

## Approaches

1. **The DevKit's own program with `--mcp`, over standard input and output (chosen).** Claude Code, Claude Desktop and Codex all start local servers this
   way. Nothing listens on the network, there is no second thing to install, and it always has the rules of the DevKit it belongs to.
2. A web server inside the running DevKit. Only works while the app is open, and needs a port and a password.
3. A separate script. Needs Node or Python, and would hold a second copy of the rules.

## What it does

The windowless program makes, checks and packs projects by itself. Only `preview` needs the app: it opens the DevKit if needed, shows the project
there, and returns a picture, the problems and the plugin's log.

| Tool | What it does |
|---|---|
| `read_guide` | The documentation for skins, themes or plugins, from inside the app |
| `create_project` | A new folder from a template: skin (blank or a bundled one), theme, plugin |
| `list_files`, `read_file`, `write_file` | For assistants without file access of their own; only inside a project folder |
| `draw_picture` | Pixel art from rows of characters and a palette, as PNG or BMP |
| `check_project` | Everything the app would refuse, ignore or correct, with file and line |
| `preview_project` | Shows it in the DevKit; can set size, light or dark, window style, sample text, and run a plugin's command |
| `pack_project` | Writes the `.npsz` or `.n4mplugin` and reads it back with the app's own loader |

## Safety

- A plugin is a program. It runs in the preview only after the person at the Mac accepted the usual permission dialog in the DevKit, for this folder and
  these permissions. An assistant cannot accept it. A theme without a program needs no question.
- No tool writes to the everyday app. Installing stays with the person.
- Files are written only inside a folder that is a project, under names the app would load, never through a link, and never over another
  package unless `replace` is set.
- Unsaved work in the DevKit is never closed: the tool says so instead.
- The preview process and the app talk through a message port of the logged-in user.

## Connecting

**DevKit > Connect Claude or Codex…** has a row each for Claude Code, Codex and Claude Desktop with Connect or Disconnect, and the command to copy for anything else.
For the first two it runs their own `mcp add`; for Claude Desktop it adds one entry to its settings file, leaves the rest as it is and keeps a copy.

## Limits

The DevKit's inspector and code editor stay for skins. Themes and plugins are shown live and checked, and edited by the assistant or any editor.
