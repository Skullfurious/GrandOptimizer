# Grand Optimizer

A performance monitor for World of Warcraft Forever (Interface 16001). It records stutters and says whether they
likely came from the game or from an addon, graphs frame rate, addon CPU and memory, and scores your computer
with three repeatable benchmarks.

## Install

Copy the `GrandOptimizer` folder into `_forever_\Interface\AddOns`, then restart the game.

No other addon is required. If another addon provides LibDataBroker and LibDBIcon, the minimap button uses them,
so button organisers can arrange it with the rest.

## Open it

- Left-click the minimap button (right-click for the menu).
- The game's addon list button.
- A key bound under Key Bindings > Grand Optimizer.
- `/gopt`

## Tabs

Hover over any button for what it does, over any graph for the value at that moment, and over any table heading
for what the column means.

| Tab | Shows |
|---|---|
| Graphs | FPS, worst frame, addon CPU and Lua memory over 15 minutes, and the session frame time curve. Click the CPU or memory graph to see each addon's share |
| Benchmark | Run all three scored tests with one button, the change since your last run here, the hardware the game reports, and past results |
| Addons | CPU and memory per addon; click a row to graph its CPU |
| Hitches | Each stutter with its likely source, an overall verdict, one thing to try, and stutters per minute by zone |

"Copy report" puts everything recorded in a window to copy with Ctrl+C. It includes your addon list with memory
use, the zones you played in, graphics settings and the graphics card name, so read it before posting it publicly.

## Reading the stutter list

A stutter is a frame longer than 40 ms and more than 2.5 times your usual frame time.

- **Addon: name** means addon code took at least half of the delay. It is a lead to test by disabling that addon.
- **Game or graphics** covers everything else: crowds, scenery, settings, disk, drivers, and the drawing of addon
  windows, which the game does not measure.
- **Memory cleanup** and **Sudden memory use** mean Lua memory dropped or grew sharply in that frame.

## Benchmarks

| Test | Measures | Time |
|---|---|---|
| CPU | A fixed Lua workload | A few seconds |
| UI drawing | Frame rate while drawing 2,000 moving squares | About 15 seconds |
| Scene | Frame rate where you stand | About 30 seconds |

Scores are relative and higher is better. Compare a score only with the same test, taken in the same place with
the same settings. Vsync and the frame rate cap are turned off during a test and put back afterwards. Stand still
and leave the camera alone.

Each result is set against the last run of the same test in the same place (the CPU test against the last one
anywhere), listing what changed: main graphics settings, addon count and players in view. Which way the camera
faces also matters and is not recorded.

To count players in view, the drawing and scene tests turn friendly nameplates on for one second before
measuring, then put your setting back. The count covers player nameplates on screen, within nameplate range, and
is left out inside instances. It does not change the score.

The game gives addons the graphics card, graphics API, screen size and operating system. It does not give the
processor model or the amount of RAM.

## Settings

Options > AddOns > Grand Optimizer, or right-click the minimap button: recording, stutter detection, graph
history, per-addon CPU history, loading log, memory reads and the minimap button.

Once after each update of this addon or the game, about 15 seconds after entering the world, it does 80 ms of
deliberate work to confirm how the game's profiler reports long frames. You may notice one brief pause.

## Loading

Each login, reload or loading screen and the 10 seconds after it are recorded apart from play: they do not count
in the session numbers or the stutter list. Hitches > Show loading lists every stutter from them, and the graphs
mark those seconds "(loading)". The profiler's session and worst times per addon still include loading.

## Checking the addon

"Check addon", on the Options page or the minimap menu, tests that Grand Optimizer works on your client and
measures its own cost. It takes about 15 seconds and shows a report you can copy.

## Limits

- The game's profiler covers addon Lua. It does not report drawing or GPU cost per addon, and misses click and
  mouseover scripts.
- "1% low" comes from 1 ms bins.
- Frames drawn while the game is in the background count like any others.

## Licence

MIT No Attribution (MIT-0). See LICENSE.txt.
