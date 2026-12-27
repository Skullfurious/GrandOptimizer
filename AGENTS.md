# Grand Optimizer

Frame time, stutter, addon CPU and memory monitor with benchmarks for World of Warcraft Forever (Interface 16001). `README.md` describes the features. Rules shared by every Grand addon are in `..\AGENTS.md` (the maintainer's working folder, not part of this repository). Read it first unless it is already in context.

## Status

- The TOC says 0.9.0; themes and languages are "Unreleased" on top of it. No tag or GitHub release exists.
- **Next:** draft release packaging modelled on `..\GrandCompassHUD`: `.pkgmeta`, `.github/workflows/release.yml` and `RELEASE_NOTES.md`, leaving out the documents and the `full-deploy` pair.
- Backlog: `NEXT_STEPS.md`.

## Facts

- Command: `/gopt`. Saved variables: `GrandOptimizerDB`. Licence: GPL-3.0-or-later (`LICENSE`); 0.9.0 was MIT-0.
- Version: `## Version` in `GrandOptimizer.toc` and `GO.version` in `Core.lua`; history in `CHANGELOG.txt`.
- Optional: Grand Creator Kit (themes), Grand Compass HUD, BugSack.
- Copied reports stay in English.
- `ThemeKit.lua` and `Locales\Locale.lua` are copies; change only the masters in `..\theme-kit` and `..\locale-kit`.
