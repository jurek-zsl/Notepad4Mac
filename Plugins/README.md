# Plugins to download

Ready-to-install plugins for Notepad4Mac. Each `.n4mplugin` file is one plugin (a zip with a `plugin.json` inside).
They are all off until you turn them on, and Notepad4Mac shows what a plugin asks for before it does.

## Install one

1. Download the `.n4mplugin` file (open it on GitHub and press **Download raw file**, or clone this repository).
2. In Notepad4Mac choose **Plugins > Install Plugin…** and pick the file.
3. Open **Plugins > Manage Plugins…**, tick the plugin and read what it asks for, then accept.

To remove one, select it in Manage Plugins and uninstall it. *Plugins > Open Plugins Folder* shows where they live.

## What is here

| Download | What it does | Asks for |
|---|---|---|
| [`notecode.n4mplugin`](notecode.n4mplugin) | **NoteCode**: turns the app into a VSCode-style code editor. Explorer, Search and Run panels, tabs, line numbers, syntax colours for 20 languages, quick open (⌘P), command palette (⇧⌘P), find in files (⇧⌘F), comment, indent and line commands, Dark+ and Light+ themes. | Window changes, read and write files **only in folders you open for it**, run programs, replace shortcuts |
| [`theme-midnight.n4mplugin`](theme-midnight.n4mplugin) | A dark blue colour theme (View > Themes). Only a theme, no code. | Nothing |
| [`chrome-zen.n4mplugin`](chrome-zen.n4mplugin) | Native title bar, no menu strip, status bar on top: a quiet writing window. | Window changes |
| [`word-goal.n4mplugin`](word-goal.n4mplugin) | A status bar counter that shows how far you are from a word goal. Click it to change the goal. | Nothing |
| [`hello-command.n4mplugin`](hello-command.n4mplugin) | The smallest useful plugin: one command, one menu item, one shortcut. Read it first if you want to write your own. | Nothing |
| [`sidebar-demo.n4mplugin`](sidebar-demo.n4mplugin) | A left sidebar and a bottom panel built from a button, a list and a tree, to show what panels can do. | Window changes |

A plugin is a program, so install only ones you trust. The ones here are built from the source in this repository:
NoteCode from [`Resources/Plugins/notecode`](../Resources/Plugins/notecode) and the others from
[`Examples/Plugins`](../Examples/Plugins). Unzip a download (or open that folder) to read exactly what it does.

## Make your own

[docs/making-plugins.md](../docs/making-plugins.md) explains the manifest, every permission and the whole JavaScript
API, with a two-minute first plugin. To share yours, pack it with `Scripts/pack-plugin.sh my-plugin/`, then send the
`.n4mplugin` file or open a pull request adding it here.

## For maintainers

These files are generated. After changing a plugin's source run `Scripts/build-plugin-downloads.sh` and commit the
result; the test suite fails if a download no longer matches its source.
