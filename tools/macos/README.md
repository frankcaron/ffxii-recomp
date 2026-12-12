# Running on macOS with Apple's Game Porting Toolkit

This runs the **Windows build** of `ffxii_recomp.exe` on a Mac through Apple's
Game Porting Toolkit (GPTK). It is not a native macOS build:

| Layer | What does it |
|---|---|
| Windows API | Wine, the copy that ships with GPTK |
| x86-64 code (the recomp exe and Wine) | Rosetta 2 |
| Direct3D 11 → Metal | D3DMetal, Apple's own translation layer |

The renderer is the game's own D3D11 path, the same one the Windows exe uses with
the system `d3d11.dll`. Under GPTK, D3DMetal stands in for that DLL.

**Status: untested.** The launcher's own checks were tested on Linux with a stand-in
Wine. Nobody has booted the game this way on a Mac yet. Treat a first run as a test,
and report what you see (CONTRIBUTING.md, "Reporting a bug").

## Why not a native Mac build

The game draws with D3D11 geometry shaders. Outside Windows the recomp reaches D3D11
through DXVK, which needs Vulkan. Neither MoltenVK nor LunarG's KosmicKrisp (the
Vulkan drivers that run on Metal) supports geometry shaders, and DXVK does not
support macOS. SwARc's `ARCHITECTURE.md` reaches the same conclusion: its plan for
macOS is SDL_GPU on Metal. A native Mac build therefore waits on the project's own
renderer (milestone 4, `analysis/vulkan-plan.md`). GPTK is the way to run on a Mac
until then.

## What you need

- A Mac with Apple silicon, on macOS 14 (Sonoma) or later. Use the newest macOS and
  GPTK you can, since D3DMetal fixes ship with them. Intel Macs are not supported by
  current GPTK releases.
- Rosetta 2: `softwareupdate --install-rosetta --agree-to-license`
- Apple's Game Porting Toolkit, from Apple's developer downloads (free Apple
  developer account). You need two things from it:
  1. GPTK's Wine (`wine64`). Install it the way the release you download describes;
     Apple has shipped it as a Homebrew formula (`apple/apple/game-porting-toolkit`)
     and as an app bundle.
  2. D3DMetal, from the "Evaluation environment for Windows games" disk image. Copy
     its `redist/lib` into the Wine tree's `lib` folder, as the GPTK Read Me says.
     With the disk image mounted, `run-gptk.sh --check` prints the exact `ditto`
     command for your install.
- Your own copy of the game, version 1.0.4.0 (Steam, Windows). The folder must hold
  `FFXII_TZA.vbf` and `x64/FFXII_TZA.exe`. Copy it from a Windows PC, or install
  the Windows Steam client inside the GPTK prefix and download it there.
- `ffxii_recomp.exe`, the Windows build (see below).

GPTK's license is for developing and evaluating games on Apple platforms. This
repository does not include or download GPTK, D3DMetal or any game file, and must not
(AGENTS.md, Rules).

## Getting `ffxii_recomp.exe`

There is no packaged release yet. Build it as in the main README, "Building":

1. Apply the SwARc patches.
2. Lift on Linux or WSL2. SwARc also supports macOS hosts, so the lift may work on
   the Mac itself, but this project has not tried it.
3. Build the runtime on Windows with MSYS2 UCRT64 clang.

Then copy `build/ffxii_recomp.exe` to the Mac. The exe links its runtime statically,
so that one file is all you need.

Rules for a build meant for the Mac:

- **Leave `FFXII_HOST_ARCH` empty.** The portable x86-64 baseline uses SSE only, and
  Rosetta 2 runs that. A `-march=native` or `x86-64-v3` build uses AVX2, which Rosetta
  may not run. Apple has documented AVX2 support in some Rosetta versions and not in
  others, so do not count on it.
- **Do not use `--renderer vulkan`.** It loads DXVK, which needs Vulkan features no Mac
  driver has. The launcher refuses it.
- Luau mods, and WebAssembly mods if you built with `FFXII_WASMTIME_DIR`, are linked
  into the exe and need nothing extra on the Mac.

## Running

```sh
tools/macos/run-gptk.sh --check --game-dir "/path/to/FINAL FANTASY XII THE ZODIAC AGE"
tools/macos/run-gptk.sh --game-dir "/path/to/FINAL FANTASY XII THE ZODIAC AGE" -- --fps 60
```

`--check` looks at everything below and exits without starting the game:

- the macOS version and Rosetta;
- GPTK's `wine64` and D3DMetal;
- the recomp exe;
- the game folder.

The launcher looks for `wine64` in this order:

1. `--wine` or `GPTK_WINE`
2. `PATH`
3. the Homebrew `game-porting-toolkit` formula
4. the Game Porting Toolkit app bundle

Options:

| Option | Meaning |
|---|---|
| `--recomp PATH` | The exe (default `build/ffxii_recomp.exe`; env `FFXII_RECOMP_EXE`) |
| `--game-dir PATH` | Your game folder (env `FFXII_GAME_DIR`) |
| `--prefix PATH` | The Wine prefix (default `$HOME/Library/Application Support/ffxii-recomp/gptk-prefix`) |
| `--hud` | Apple's Metal performance HUD (`MTL_HUD_ENABLED=1`) |
| `--log FILE` | Also write the output to a file |
| `-- ARGS` | Passed to `ffxii_recomp.exe` unchanged (`--fps`, `--mods-dir`, `--interp`, ...) |

The Windows build is portable: saves and settings live in `data/ffxii` next to
`ffxii_recomp.exe`, not inside the Wine prefix.

## What to check on a first run

These are open questions. Please report them with the log tail.

- Does the title screen draw? D3DMetal has to handle the game's geometry shaders.
  Apple does not publish a feature list that confirms this.
- Is the frame rate steady at 60, and at `--fps 120` on a 120 Hz display? Rosetta
  translates the recomp's code, so expect a lower ceiling than on a Windows PC.
- Does the guest arena reserve succeed? The Windows build reserves a large range at a
  fixed high address. Wine under Rosetta should allow it, but a `FATAL` at startup
  about memory would point here.
- Pad input: XInput goes through SDL3 in the recomp, so a controller macOS sees
  should work.
