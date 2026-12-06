# Changelog

## Unreleased

- New: the wheel has 12 slots (30 degrees each), drawn in the style of WoW Forever's own radial menu. Empty slots stay on the wheel, greyed, so slices never move around.
- New: quest items. The top slot fills itself with the usable quest items in your bags: one item, A uses it; more than one, A opens a list of them. It's greyed when you have none.
- Changed: your wheel moves to the new layout by itself. Up, right, down and left stay where they were; your old top slice moves one step clockwise to make room for quest items; the diagonals move to the nearest slot clockwise. Slots 5, 8 and 11 start empty.
- Changed: folders show 12 per page and hold up to 48.
- Changed: on the d-pad, up and down jump to the top or bottom; left and right step round the wheel, so every slot can be reached.
- Changed: the stick holds a slice a few degrees past its edge, so the selection doesn't flicker between neighbours.

## 1.0.2 (2026-12-05)

- Changed: setting the wheel button keeps the settings window open. Your press is read straight from the controller (the menu ignores it), and the bar slot is worked out the way WoW Forever's bar does it. B cancels.
- Changed: the left stick keeps moving your character while the wheel is open (so you can keep steering an auto-run). While you push the right stick to pick a slice, it doesn't turn the camera; the left stick pauses only during that push.
- Fixed: "An action was blocked" popups (SetPreferredGamepadInteractTarget). Gamepad Wheel no longer clears or resets its bindings when combat starts or ends, or at login, unless something changed; doing that could disturb WoW Forever's own gamepad UI.

## 1.0.0 (2026-12-03)

First release.

- The wheel looks like WoW Forever's own radial menu (Start): same art, layout, sounds and button icons.
- One wheel button opens a radial wheel: a d-pad or face button on any LT/RT layer, or a bumper, stick click or keyboard key.
- The right stick (or left, in settings) points at a slice, A uses it, B backs out of a folder or closes the wheel. The d-pad and mouse work too.
- Up to 8 slices per wheel. Folders open a second wheel of 8.
- Slices can be spells, items, toys, macros, mounts, emotes and chat commands, or smart slices: Best food, Best drink, Mount and Hearthstone.
- Default wheel: Best food, Best drink, Mount, Hearthstone, and folders for Toys, Buffs, Professions and Emotes.
- Edit the wheel with the mouse under Options → AddOns → Gamepad Wheel (or `/gwheel`): drag things onto slots, or use Set... for smart slices, emotes and folders.
- Smart folders: Toys and Professions fill themselves with up to 8 of your toys and profession spells.
- Folders hold up to 40 slices in pages of 8; the bumpers (or mouse wheel) flip pages.
- A picker on the settings page lists your spells, profession spells, bag items, toys, mounts, macros and emotes, with search, so no other window is needed. Folders also get "Fill with..." options.
- Out of combat only; the wheel closes when combat starts.
- `/gwheel reset` puts your bar slot back; `/gwheel debug` for bug reports.
