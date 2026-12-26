# Cooldown Manager Profiles - look and layout rules

The window is an Operate surface: a player opens it, saves or loads a layout and leaves. The look is dark, flat and quiet; gold marks titles, the layout in use and the one main button. This file describes the window as it is; change it when a correction changes the look.

## Source of truth

Colors, borders and spacing come from the LibVelvet-1.0 copy in `Libs/` (`Tokens.lua`). Gap is 8, padding 12, borders are 1 px flat. No color is written into `UI.lua`, except the two of the "Made in Ukraine" line.

## Window

- 600 x 620, one size, movable, one scrolling column. Menu on the left: Layouts, Share, Settings.
- The footer shows the result of the last action on the left and "Undo last load" on the right, only while it can work. The message goes away when the page or the class changes.
- A question opens as a dialog inside the window, over a dark shade. Its text names what will be lost, one layout per line, and says which of them are saved.

## Layouts page

- Order: what the game uses now, my sets, ready-made layouts, templates from older versions, copies made with `/cm save`. The last two show only when there are any.
- A box is a set: title and its buttons in one line, the rule under both. A row is a layout: name, spec and state under it, buttons on the right in the order Load, Share, Rename, Delete. Buttons of a set name the set: Load all, Share all, Rename set, Delete set.
- The state under the name is text ("in use", "for another spec"), and gold only repeats it.
- "Save my current layout" is the only gold button of the page.
- For another class there is no Load, and the first box says why.

## Copy

Short and plain: layout, set, load, save, share. No "profile", "sync", "serialize" or "CDM" in the window.
