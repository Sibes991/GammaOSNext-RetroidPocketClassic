# Fixed test scenes

One scene per app, the same every run. Make a savestate at the start of each scene the first time
and always load that savestate. Fill in the game and the exact spot once, then never change them;
otherwise before/after numbers can't be compared.

Run each from PowerShell in the repo folder: `.\bench.ps1 <app> "<game>" 10` (it runs tools/perf/bench.sh through Git Bash)

| App | What makes a good scene | Your game | Exact spot / savestate | Settings to keep fixed |
|---|---|---|---|---|
| Dolphin (MMJR2) | A 3D GameCube game you play, in a busy area (many characters, effects) | | | Backend, internal resolution 1x, shader mode, dual core |
| melonDS | A 3D DS game (2D games won't stress anything) | | | Renderer, internal resolution, JIT on |
| RetroArch | The core and shader you use most, e.g. PS1 or N64, in an action scene | | | Core name and version, shader preset, run-ahead off |
| GameNative | Three PC games, below | | | Container: driver, DXVK/VKD3D version, resolution, CPU list, FPS limit |
| GameHub (not installed) | Same games as GameNative, if you install GameHub | | | Same as above |

### RetroArch

Current RetroArch settings (`com.retroarch.aarch64` 1.22.2): video driver **gl**, shaders off,
threaded video off, run-ahead off, frame delay 0, **audio latency 128 ms** (higher than usual,
so sound lags; lowering it is a later A/B test because it can bring back crackle). Saves exist
only for **mGBA**.

These systems are light for the Classic; the **core** sets the cost more than the game does.
The tests show which core holds full speed with the least battery and heat. Write down the
core name and version with every run (Main Menu > Information > Core Information).

| System | Cores to compare later | What to measure | Test spot | Command |
|---|---|---|---|---|
| **PS1** | PCSX ReARMed (lightest on ARM) vs SwanStation / Beetle PSX HW (heavier; needed for upscaling) | The only one that can get heavy: a 3D game, ideally with upscaling on | **Crash Bandicoot**: first level (N. Sanity Beach in Crash 1; the first Warp Room level in Crash 2/3), same savestate at the start | `.\bench.ps1 retroarch "PS1 Crash Bandicoot" 10` |
| **SNES** | Snes9x (current) vs bsnes (accurate, much heavier) | Full speed with Snes9x is near certain; this is a battery reference, or a test of bsnes | **Mario** (e.g. Super Mario World, Yoshi's Island 1), same savestate. Yoshi's Island and Mario RPG use extra chips and are heavier for bsnes | `.\bench.ps1 retroarch "SNES Mario" 10` |
| **GBA** | mGBA (what you use) vs gpSP (lighter) | Battery and heat; full speed is near certain | **Pokémon** (GBA), your mGBA savestate: walk a town and do one battle | `.\bench.ps1 retroarch "GBA Pokemon" 10` |
| **GBC** | Gambatte vs SameBoy vs mGBA | Battery reference | **Pokémon** (GBC), same savestate: walk a town and do one battle | `.\bench.ps1 retroarch "GBC Pokemon" 10` |

For the light systems, run with the cable **unplugged** so battery drain per hour is recorded.
That number is the main result for them.

### melonDS games

Two melonDS builds are installed: 2.0.1 and the 2.0.1 nightly. Use the one you normally play on
and write it down. DS games are light for this chip, so most of these tests are about holding
a steady 60 fps (100% speed) and about battery and heat, not raw speed. Keep the renderer and
internal resolution the same in every run: the software renderer runs on the CPU, the OpenGL
renderer (needed for upscaling) on the GPU.

| Game | What to measure | Test spot | Command |
|---|---|---|---|
| **Pokémon Black 2 / White 2** | The heaviest DS scene of the four: 3D city, many NPCs. Look for drops below 100% speed. | **Castelia City**: walk the same street loop for 10 min | `.\bench.ps1 melonds "BW2 Castelia" 10` |
| **Pokémon Platinum** | A 3D overworld city plus a battle. | Jubilife City: walk the same loop, then one wild battle on Route 202 from the same save | `.\bench.ps1 melonds "Platinum Jubilife" 10` |
| **Mario & Luigi: Bowser's Inside Story** | Busy 2D sprites and scaling in battles; probably full speed. | One battle from the same save, repeated for 10 min | `.\bench.ps1 melonds "Bowsers Inside Story battle" 10` |
| **New Super Mario Bros.** | Light 2.5D; mainly a battery and heat reference. | World 1-1, replayed for 10 min | `.\bench.ps1 melonds "NSMB 1-1" 10` |

Settings to write down before the baseline: renderer (Software / OpenGL), internal resolution,
JIT on/off, threaded software renderer on/off, audio interpolation, and frame skip if any.

### Dolphin games

Two Dolphin builds are installed: MMJR (5.0-15538) and MMJR2 (2.1-18025-r2). Run the baseline in
the one you normally use, and write which one in the Settings column. Keep internal resolution at
**1x native** for every baseline run.

| Game | Known issues (Dolphin wiki) | What to measure | Test spot | Command |
|---|---|---|---|---|
| **Super Mario Sunshine** (GC) | Opening the map slows emulation badly until the transition ends (don't open it during the test). Props like the Bianco Hills bridge shake with dual core on; the fix, *Synchronize GPU Thread*, costs speed. | The heaviest GPU load of the four: water and goop. Expect the GPU near 100% busy. | Delfino Plaza: run the same loop round the plaza and the shine gate for 10 min, map closed | `.\bench.ps1 dolphin "Sunshine Delfino" 10` |
| **Super Mario Strikers** (GC) | None listed. | CPU and GPU together during a full match. | Exhibition match, same two teams and same stadium every time, CPU vs CPU if you want it hands-off | `.\bench.ps1 dolphin "Strikers GC" 10` |
| **Mario Strikers Charged** (Wii) | Freeze Frame photos show as black boxes unless *Store EFB Copies to Texture Only* is off (costs some speed). Bloom misaligns above 1x. | Heaviest stadium for effects. | Exhibition match in **The Lava Pit**, same teams every time | `.\bench.ps1 dolphin "Strikers Charged Lava Pit" 10` |
| **Super Paper Mario** (Wii) | None. Uses Bounding Box, which costs GPU time on Android. | Probably runs full speed; a lighter Wii reference. | Flipside, walking the same route between floors | `.\bench.ps1 dolphin "Super Paper Mario Flipside" 10` |

Before each baseline run in Dolphin, write these settings in the Settings column: video
backend (Vulkan / OpenGL), internal resolution, *Skip EFB Access from CPU*, *Store EFB Copies
to Texture Only*, shader compilation mode, dual core on/off, and *Synchronize GPU Thread*.
Changing any of them later is a separate A/B test.

### GameNative games

What other players see on GameNative (gamenative.app "Will it run", sessions up to mid-November 2026):

| Game | Classic data | What to measure | Test spot (pick one, then never change it) | Command |
|---|---|---|---|---|
| **Deltarune** (GameMaker, 2D) | Great: 88% of 98 Classic sessions playable, median **30 fps** | Already at its built-in 30 fps cap. Watch battery drain, heat and stutter, not FPS. Good control run. | A save point you can reload: walk the same route in Castle Town for 10 min | `.\bench.ps1 gamenative "Deltarune" 10` |
| **South Park: The Stick of Truth** (DirectX 9) | Too few Classic sessions to rate. Faster handhelds also sit at about 29 fps | Whether it holds 30 fps in busy areas, and CPU vs GPU limit | Walking the main street of South Park town, with NPCs on screen | `.\bench.ps1 gamenative "Stick of Truth" 10` |
| **Hades II** (DirectX 12 / Vulkan) | **Unreliable**: only 52% of 21 Classic sessions playable, but median **50 fps** when it runs | Crashes and kills, not speed. The run's `.kills.log` shows whether Android killed Wine processes. | The Crossroads hub, then the first Erebus room | `.\bench.ps1 gamenative "Hades II" 10` |

**Hades II won't start with its auto-applied config** (diagnosed 2026-11-28). GameNative applied
a community config matched to a Samsung Xclipse 960 phone, which brings vkd3d-proton **3.0.1**.
Since 3.0, vkd3d-proton passes root constant buffers on Qualcomm GPUs through push descriptors,
which needs a 5th descriptor set. Turnip on the Adreno 613 exposes 4, and the stock Qualcomm
driver also 4. The Wine log shows `Root signature requires 5 descriptor sets, but device only
supports 4`, followed by the game's "make sure you have a D3D12 compatible GPU" error. Fixes, in
order (all confirmed in source code, not yet tested on this device):

1. Edit Container > **VKD3D Version: 2.14.1** (GameNative's own default for A12). Keep the
   "Turnip v26.1.0 A12 Fix" driver; never use the stock Qualcomm driver for this game.
2. Or keep 3.0.x and add the environment variable `VKD3D_CONFIG=force_raw_va_cbv` (some GPU
   speed cost).
3. Or add `tu_dont_reserve_descriptor_set=true` (unlocks Turnip's reserved 5th set; upstream
   Mesa's fix, not yet in any release).
4. Also fix the CPU lists, which came from a 10-core phone: CPU list `0-7`, WoW64 list `0-7`.

No Vulkan launch option exists: Hades II on Windows ships only DirectX 12. Officially the
device is below Hades II's minimum (GTX 950, 8 GB RAM), so expect it to be heavy once it runs.

For the baseline, **don't change any container settings first**. Write down what each container uses now (graphics driver, DXVK/VKD3D version, screen size, CPU list, FPS limit) in the Settings column. Those are the "before" settings the later A/B tests change one at a time.

If Hades II crashes during the baseline, note when it happened and keep the run. The crash itself is the measurement, and the kill log shows whether the phantom-process limit caused it.

Record FPS (or speed %) from each app's own overlay. To turn it on:

- Dolphin: Settings > Graphics > Show FPS
- melonDS: Settings > Video > Show FPS
- RetroArch: Settings > On-Screen Display > On-Screen Notifications > Display Framerate
- GameNative: performance HUD in the container's settings

Baseline results on v1.0.0 go in `docs/baseline-v1.0.0.md`.
