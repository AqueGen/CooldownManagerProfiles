# Cooldown Manager Profiles

[![CurseForge](https://img.shields.io/badge/CurseForge-CooldownManagerProfiles-orange)](https://www.curseforge.com/wow/addons/cooldown-manager-profiles)
[![Wago Addons](https://img.shields.io/badge/Wago-CooldownManagerProfiles-teal)](https://addons.wago.io/addons/EGPeA3N1)
[![License](https://img.shields.io/badge/License-All%20rights%20reserved-lightgrey.svg)](LICENSE)
[![WoW Version](https://img.shields.io/badge/WoW-12.0.1+-brightgreen)](https://worldofwarcraft.com)

Keeps your layouts of Blizzard's Cooldown Manager and loads them on any character: which icons stand there and in what order.

## Features

- **Save** - keep the layout you use now in a set. A set is shared by all your characters and holds layouts for every class.
- **Load** - put one layout next to the ones you have, or load the whole set for your class. On patch 12.2 it happens at once, with Undo. On earlier patches the game needs a reload, and the addon asks first.
- **Ready-made layouts** - layouts by Luxthos for every class and spec.
- **Share** - turn a layout or a set into a text, or import one. The text is a plain Cooldown Manager string. Texts from older versions of the addon still work.
- **One set on all characters** - optional: at login a character that does not have the layouts of the chosen set asks if it should load them.
- **Minimap button** - left-click opens the window.

## Installation

Install via your preferred addon manager:

- [CurseForge](https://www.curseforge.com/wow/addons/cooldown-manager-profiles)
- [Wago Addons](https://addons.wago.io/addons/EGPeA3N1)
- [GitHub Releases](https://github.com/AqueGen/CooldownManagerProfiles/releases)

Type `/cm` to open the main window.

## Slash Commands

| Command            | Description                                                                     |
| ------------------ | ------------------------------------------------------------------------------- |
| `/cm`              | Open or close the window                                                        |
| `/cm save <name>`  | Copy all layouts of this character under a name                                 |
| `/cm load <name>`  | Load such a copy, or a set with this name (replaces this character's layouts)   |
| `/cm list`         | List copies, sets and the layouts in the game                                   |
| `/cm import`       | Open the Share page (`/cm export` does the same)                                |
| `/cm settings`     | Open the Settings page                                                          |
| `/cm help`         | Show the commands                                                               |

## Text formats

Sharing gives a plain Cooldown Manager string (`1|...`). Import also reads the texts of older versions: `CM2P:`, `CM2C:`, `CM2L:` and `CM2T:`.

## Data Storage

All data is stored in `CooldownManagerProfilesDB` (WoW SavedVariables):

- **Account-wide**: your sets, templates from older versions, settings
- **Per character**: copies made with `/cm save`

## Migrating from CooldownMaster

The addon was renamed from **CooldownMaster** to **CooldownManagerProfiles**. Your saved data is not lost, but WoW won't transfer it automatically because the addon folder name changed.

To migrate manually:

1. **Close WoW completely** (not just `/reload`).
2. Open the `WTF/Account/<YourAccount>/SavedVariables/` folder.
3. Open `CooldownMaster.lua` in a text editor.
4. Replace `CooldownMasterDB` with `CooldownManagerProfilesDB` (there should be one occurrence at the top).
5. Save the file as `CooldownManagerProfiles.lua` in the same folder.
6. Launch WoW — all your profiles and templates will be back.

## Requirements

- World of Warcraft Retail
- Blizzard Cooldown Manager must be available (ships with the game)
