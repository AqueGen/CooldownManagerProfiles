# Changelog

## [3.0.0](https://github.com/AqueGen/CooldownManagerProfiles/compare/v2.3.2...v3.0.0) (2026-12-26)


### ⚠ BREAKING CHANGES

* load layouts without a reload and use one simple window ([#21](https://github.com/AqueGen/CooldownManagerProfiles/issues/21))

### Features

* load layouts without a reload and use one simple window ([#21](https://github.com/AqueGen/CooldownManagerProfiles/issues/21)) ([a825982](https://github.com/AqueGen/CooldownManagerProfiles/commit/a8259820e9535712d5bee0d1fe1acac94180b35d))

## [2.3.2](https://github.com/AqueGen/CooldownManagerProfiles/compare/v2.3.1...v2.3.2) (2026-12-02)


### Bug Fixes

* **toc:** support 12.1.7 (interface 120107) ([#19](https://github.com/AqueGen/CooldownManagerProfiles/issues/19)) ([cd54e14](https://github.com/AqueGen/CooldownManagerProfiles/commit/cd54e14d5cb758cbaa3effa624215f241cfea20f))

## [2.3.1](https://github.com/AqueGen/CooldownManagerProfiles/compare/v2.3.0...v2.3.1) (2026-10-08)


### Miscellaneous Chores

* release 2.3.1 ([1c6e792](https://github.com/AqueGen/CooldownManagerProfiles/commit/1c6e792b6bf8bf2325a60531ed0cab3a5f4dae20))

## [2.3.0](https://github.com/AqueGen/CooldownManagerProfiles/compare/v2.2.0...v2.3.0) (2026-09-08)


### Features

* sign the window - Made in Ukraine ([#10](https://github.com/AqueGen/CooldownManagerProfiles/issues/10)) ([bfec747](https://github.com/AqueGen/CooldownManagerProfiles/commit/bfec7477453e2f3f3b6c4d08e3c9989b8ab361b2))

## [2.2.0](https://github.com/AqueGen/CooldownManagerProfiles/compare/v2.1.9...v2.2.0) (2026-08-13)


### Features

* add Made in Ukraine footer to settings panel ([#6](https://github.com/AqueGen/CooldownManagerProfiles/issues/6)) ([d5a85da](https://github.com/AqueGen/CooldownManagerProfiles/commit/d5a85da9aad73a97e27a96a5daa118303a40b9b0))


### Bug Fixes

* never build a realm-less character key ([#7](https://github.com/AqueGen/CooldownManagerProfiles/issues/7)) ([be3732b](https://github.com/AqueGen/CooldownManagerProfiles/commit/be3732b5a89e3d8d37b1918a779b56e16aac2087))

## [2.1.9](https://github.com/AqueGen/CooldownManagerProfiles/compare/v2.1.8...v2.1.9) (2026-08-12)


### Bug Fixes

* update Luxthos presets to latest 12.1.0 layouts ([#4](https://github.com/AqueGen/CooldownManagerProfiles/issues/4)) ([7a4623b](https://github.com/AqueGen/CooldownManagerProfiles/commit/7a4623b99b102d9bae8d2364183d74a90e5351b1))

## [2.1.8] - 2026-08-05

### Added

- Support for WoW 12.1.0.
- Adding a template to a read-only preset now offers to copy the preset into
  My Profiles and add the template to the copy, in one click ("Copy & Add").

### Fixed

- "+Profile" in the Template Library no longer fails with "Profile not found."
  when a preset is selected.
- Import now rejects export strings made with a newer addon version with a clear
  message instead of silently accepting incompatible data.
- Exported data containing infinite numeric values no longer fails to import.
