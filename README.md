# Tuck

A drag-and-drop shelf for macOS. Start dragging anything and a shelf slides in from the screen edge. Drop items on it, switch apps, Spaces or full-screen windows, then drag them out wherever they go.

## Build & run

```bash
./build.sh                      # builds build/Tuck.app (needs only Xcode Command Line Tools, macOS 14+, Apple Silicon)
open build/Tuck.app
```
Move `Tuck.app` to `/Applications` so "Open at login" and the Finder "Add to Tuck" service work reliably.

## Features
- **Shelf** at the left or right edge with a glass look on macOS 26+. Drag the grip to move it; it snaps to the nearest edge.
- **Triggers:** show when a drag starts, when the cursor reaches the edge, next to the cursor, or only manually. Hold **fn** mid-drag to toggle. Drag onto the menu bar icon to show it. You can list apps where it never appears automatically.
- **Holds anything:** files, folders, file promises (Photos, Mail, browsers), images, text snippets, links and colors. Text, images, links and colors are saved as real files.
- **Stacks:** files dropped together become one stack. You can unstack, combine items into a stack, or list a stack's contents in the menu.
- **Drag out** like Finder (⌥ copy, ⌘ move). Items are removed after dragging out unless **locked** (⌥-click a lock to lock or unlock everything).
- **Item actions:** Open, Open With, Show in Finder, Quick Look (Space), Copy, Copy Path, Copy Color As (Hex/RGB/HSL), Share, Rename (inline), Lock, Remove. Badges mark missing files and files in the Trash.
- **Keyboard:** Space, ⌫, ↩, ⌘↩ reveal, ↑/↓, ⌘A, ⌘C, ⌘V paste clipboard, ⌘Z restore last removed, Esc.
- **Global shortcut (default F5):** tap to toggle, double-tap to save the clipboard, hold to bring back the last removed items. You can also set a paste-to-shelf shortcut and a clipboard-history shortcut (⌃⌥⌘V).
- **Recently Removed:** restore earlier removals from the shelf menu, the menu bar menu or by holding F5.
- **Clipboard History:** up to 200 items, with search, filters, pins and drag-out. It skips password managers and private items, and you can list apps to ignore. The menu bar submenu has subtitles; hold ⌥ to send an item to the shelf.
- **Idle behaviour:** stay on screen, tuck into a small edge tab, or hide. It can also hide when empty.
- **Other ways in:** Finder Services › Add to Tuck, drop onto the Dock icon, `open -a Tuck file`, and optional automatic screenshots.
- **Settings:** General, Shelf, Behavior, Clipboard, Advanced and About, plus a welcome screen on first launch.

Data lives in `~/Library/Application Support/Tuck`.
