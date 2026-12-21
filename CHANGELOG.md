# Changelog

All notable changes to MacSciriat are listed here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [1.2] - 2026-12-21

### Added
- **Homebrew** section:
  - Every installed formula and cask with its real size on disk. Cask sizes include the app in Applications.
  - Each formula shows which formulae use it, whether an update is available, whether it is pinned and how many versions are installed.
  - Filters for formulae installed by you or as dependencies, plus package search.
  - Reclaimable space: old versions and cached downloads (`brew cleanup --prune=all`) and dependencies no longer needed (`brew autoremove`).
  - Uninstall formulae and casks. A formula still needed by others can't be uninstalled, and hovering the button explains why.
- `-section homebrew` launch option.

## [1.1] - 2026-11-29

### Added
- English localization. The app follows the system language (English or Italian).
- App icon in the Dock, Finder and the Cmd+Tab switcher, also when running with `swift run`.

### Changed
- Universal build for Apple Silicon and Intel.

## [1.0] - 2026-11-28

### Added
- First release:
  - Explore with a treemap and live updates.
  - Largest Files.
  - Guided Cleanup, including browser and developer caches.
  - Docker.
  - LLM Models.
  - Xcode Simulators.
  - Time Machine & Backups.

[1.2]: https://github.com/cascarpato/MacSciriat/compare/v1.1...v1.2
[1.1]: https://github.com/cascarpato/MacSciriat/compare/v1.0...v1.1
[1.0]: https://github.com/cascarpato/MacSciriat/releases/tag/v1.0
