# Changelog

## 1.0.3 (2026-12-06)

- New: the editor works with the controller. The d-pad moves a gold highlight around the editor (wheel button, wheels, slot icons, Set..., Up, Down, Clear), A presses it, B goes back, and LB / RB switch the wheel you're editing. In the Set... menu and the picker the d-pad moves through the entries (left / right in the picker jump a page) and LB / RB switch the picker's lists. Anything pressed with a trigger held still goes to your bars.
- Changed: the editor has its own window (opened by `/gwheel`, the minimap addon menu, Y on the wheel, or a button in Options → AddOns). Opening Blizzard's Options from the wheel could make the game block an action ("Interface action failed because of an AddOn").
- New: more than one wheel. Add up to 5 wheels in the settings (each with its own name and slices) and cycle through them with LB / RB, like the pages of WoW Forever's own radial menu. The wheel opens on the one you used last. Your current wheel becomes Wheel 1.
- New: *Quest items* smart slice, for any slot: your usable quest items. One item: A uses it. More than one: A opens a list of them. None: the slice is greyed.
- New: Y on the wheel opens the editor at what you were looking at (the main wheel, or the open folder), to add, remove or change entries.
- Fixed: the Professions list (and the self-filling Professions folder) came up empty in WoW Forever. It now reads your professions the way the game lists them, so Cooking, First Aid, Fishing, Smelting, Disenchant, tracking and so on show up.
- New: pets. A Pets list in the picker (your collected pets, favorites first, plus companion pet items in your bags), a *Random pet* smart slice, "Fill with pets" for folders, and pets can be dragged from the pet collection.
- Changed: the picker no longer has a Spells list (too long to be useful on a wheel). Profession spells are still there, and spells can still be dragged onto a slot.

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
