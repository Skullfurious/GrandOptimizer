# Grand Optimizer

**A real-time frame-time, stutter, and addon profiler with repeatable hardware benchmarks for World of Warcraft Forever (`1.60.1 / 1.60.2`, Interface `16001`).**

Grand Optimizer graphs your FPS, worst frames, addon CPU, and Lua memory over time, isolates stutters to tell you whether a hitch came from an addon or the game engine, and runs three repeatable scored benchmarks so you can measure graphics or addon changes objectively.

---

## Highlights

- **Automatic Stutter Attribution** — Flags frames longer than `40 ms` and `> 2.5×` your baseline frame time, classifying each hitch as **Addon: \<name\>**, **Game or graphics**, **Memory cleanup**, or **Sudden memory use**, complete with a session verdict, zone breakdown, and actionable suggestion.
- **Live 15-Minute Telemetry Graphs** — Visualizes FPS, worst frame time, addon CPU, Lua memory, and session frame-time distribution (with 1% lows). Click any point on the CPU or memory graph to inspect per-addon share at that exact moment.
- **Three Repeatable Benchmarks** — Run **CPU**, **UI Drawing**, and **Scene** tests in one click, compare scores against your last run in the same spot, and see what changed (graphics settings, addon count, players in view).
- **Loading-Screen Isolation** — Login, `/reload`, and loading screens (plus 10 seconds of settling time) are tracked separately so loading hitches never pollute your gameplay metrics.
- **Copyable Diagnostic Reports & Self-Check** — Export a complete summary via **Copy report**, or run **Check addon** (~15 s) to verify profiler behavior and measure Grand Optimizer's own overhead.

---

## Installation & Access

1. Copy `GrandOptimizer` into `World of Warcraft\_forever_\Interface\AddOns\` and restart the game client.
2. No dependencies required (automatically integrates with `LibDataBroker` / `LibDBIcon` if provided by another addon).
3. Open Grand Optimizer via:
   - **Left-click** the minimap button *(right-click for quick menu)*
   - `/gopt`
   - The Addon Compartment button
   - A custom keybind under `Key Bindings > Grand Optimizer`

---

## Interface Tabs

| Tab | What It Shows |
|---|---|
| **Graphs** | 15-minute FPS, worst-frame, addon CPU, and Lua memory charts plus the session frame-time curve (click CPU/memory graphs to inspect per-addon share) |
| **Benchmark** | One-click scored CPU, UI Drawing, and Scene benchmarks, deltas against prior runs, reported hardware, and test history |
| **Addons** | Per-addon CPU and Lua memory table (click any row to graph that addon's CPU history) |
| **Hitches** | Individual stutters with likely cause, overall verdict, recommended next step, zone stutter rates, and optional loading-screen view |

---

## Benchmarks

| Test | What It Measures | Duration |
|---|---|---|
| **CPU** | Fixed Lua compute workload | A few seconds |
| **UI Drawing** | Frame rate while animating 2,000 moving textures | ~15 seconds |
| **Scene** | Live world frame rate where you stand | ~30 seconds |

Scores are relative (higher is better). For fair comparisons, stand still with the camera steady in the same location. VSync and the FPS cap are temporarily lifted during tests and restored automatically afterward. During **UI Drawing** and **Scene**, friendly nameplates briefly toggle for 1 second outside instances to count nearby players without affecting the score.

---

## Settings & Calibration

Open `Esc > Options > AddOns > Grand Optimizer` (or right-click the minimap button) to configure recording, stutter thresholds, graph history, per-addon CPU tracking, loading logs, memory reads, and the minimap button.

- **One-Time Calibration:** Once per addon or client update (~15 s after entering the world), Grand Optimizer runs a single 80 ms calibration pulse to verify how the client profiler reports long frames.
- **Privacy Note:** **Copy report** includes your addon list, memory usage, visited zones, graphics settings, and GPU name—review before sharing publicly.

---

## Known Client Limits

- The client profiler measures addon Lua execution only; GPU/frame rendering cost and click/mouseover script overhead are not attributed per addon.
- `1% low` is computed from `1 ms` frame-time histogram bins.
- Backgrounded client frames are recorded alongside foreground frames.

---

## License

GNU General Public License v3.0 or later. See `LICENSE` and `NOTICE.md`. Version `0.9.0` was released under MIT No Attribution (`MIT-0`), and copies of it stay under that license.
