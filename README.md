# Gamepad Wheel

A radial wheel for **WoW Forever**'s gamepad UI, for everything that shouldn't take up a button: food, drink, mounts, your hearthstone, toys, buffs, emotes. One button opens the wheel, the stick picks a slice, and **A** uses it.

> **Disclaimer:** Gamepad Wheel was coded by Claude, an AI that has never eaten a Tough Jerky, ridden a horse, or waved at anyone. All bugs are lovingly AI-generated; all fixes were earned in Goldshire.

Gamepad Wheel adds to the game's own UI instead of replacing it. It has one frame (the wheel), and its settings live in the game's Options window.

## Features

- **Looks like part of the game:** the wheel follows WoW Forever's own radial menu (the menu you get from Start): its header, page dots, footer, sounds and Xbox / PlayStation button icons, with a 12-segment wheel in the same style.
- **One button opens the wheel:** a d-pad or face button on any LT/RT layer (for example LT + RT + d-pad Up), or a bumper, stick click or keyboard key.
- **Stick to choose, A to use, B to go back:** the right stick points at a slice (switchable to the left stick). The d-pad works too, and so does the mouse.
- **12 slices, plus folders:** a slice can be a folder that opens a second wheel of its own 12 slices, so the things you use most are one flick away and everything else is two. Empty slots stay on the wheel, greyed, so nothing moves around.
- **Quest items at the top:** usable quest items in your bags (the ones you have to use on something) show up in the top slot by themselves. One item: A uses it. More than one: A opens a list of them. No quest items: the slot is greyed.
- **Fully customizable:** drag a spell, item, toy, macro or mount onto any slice, or add:
  - **Smart slices** that pick from your bags each time: *Best food*, *Best drink*, *Mount* (a random favorite from your collection, or the mount in your bags) and *Hearthstone*.
  - **Emotes and chat commands:** `/wave`, `/cheer`, `/s Hello!`, `/e tips their hat`...
  - **Folders.**
- **Sensible defaults:** Best food, Best drink, Mount, Hearthstone, then folders for Toys, Buffs, Professions and Emotes (with 8 emotes already in it), with quest items at the top.
- **Smart folders:** Toys and Professions fill themselves with up to 12 of your toys and profession spells the first time there's something to add. After that they're yours to change.
- **Pages:** a folder holds up to 48 slices, in pages of 12. Flip pages with the bumpers (or the mouse wheel).
- **Set up without leaving the settings page:** click a slot's icon to pick from lists of your spells, profession spells, bag items, toys, mounts, macros and emotes (with search). Dragging from your spellbook or bags works too.
- **Minimap addon menu entry** and a settings page under **Options → AddOns → Gamepad Wheel**.

## Install

1. Download the latest release and unzip it into:
   `World of Warcraft\_forever_\Interface\AddOns\`
2. Make sure the folder is called `GamepadWheel` and contains `GamepadWheel.toc`.
3. Turn on the gamepad UI and log in.
4. Type `/gwheel`, click **Wheel button**, and press the button you want (hold LT and/or RT to use that layer; B cancels). The settings window stays open.
5. Change any slot: click its icon to pick from a list, or use **Set...** for smart slices, emotes and folders. Click a folder's icon to edit what's inside.

Setting up the wheel is done with the mouse. Using it is all controller.

## Using the wheel

| Button | What it does |
| --- | --- |
| Wheel button | Open the wheel (press again to close) |
| Right stick (or left) | Point at a slice (the camera stays still while you choose) |
| Left stick | Keeps moving your character, like the game's own radial |
| D-pad | Up / down: jump to the top or bottom slice. Left / right: step round the wheel |
| A | Use the slice, or open a folder |
| LB / RB | Previous / next page (folders with more than 12) |
| B | Back out of a folder, or close the wheel |

The wheel works **out of combat only**, and closes when combat starts.

## Important: what Gamepad Wheel changes

1. **The bar slot you pick** for the wheel button gets a small macro (`GW Wheel`). It replaces what was there until you clear it, so pick an empty slot.
2. **While the wheel is open,** the d-pad, A and B (and Enter / Escape) drive the wheel instead of the game. They go back to normal the moment it closes.

**To undo everything,** type `/gwheel reset` or click **Reset Gamepad Wheel...** in the settings. Your bar slot goes back to how it was and the macro is deleted. Your slot is also put back when you log out, so disabling the addon leaves your bars as they were.

## Commands

| Command | What it does |
| --- | --- |
| `/gwheel` | Open settings (edit the wheel) |
| `/gwheel open` | Open or close the wheel |
| `/gwheel bind` | Set the wheel button |
| `/gwheel reset` | Undo Gamepad Wheel's changes to your bars |
| `/gwheel debug` | Show diagnostic info (selectable text, handy for bug reports), plus a live stick readout |

## Known limitations

- Built for WoW Forever's **gamepad UI**. It reads the gamepad bar to find your slot.
- **Out of combat only.** Potions and other combat items belong on your normal buttons.
- The wheel's slices are per character (spells and bags are), and so is the wheel button.
- *Best food* and *Best drink* pick what you can use with the highest required level. Items that are both food and drink aren't picked by either yet.
- Buttons and slices can't be changed during combat.

## Reporting bugs

Please open an issue with:
- what you did and what happened instead,
- the output of `/gwheel debug` (it opens already selected, so just press Ctrl+C),
- any Lua error text (`/console scriptErrors 1` shows errors in game).

## Updating for new patches

Each WoW Forever patch changes the interface number. If the game lists Gamepad Wheel as *out of date*, update the `## Interface:` line in `GamepadWheel.toc`. You can find the current number with:

```
/run print(select(4, GetBuildInfo()))
```

## License

MIT. See [LICENSE](LICENSE).
