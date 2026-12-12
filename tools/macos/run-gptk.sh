#!/bin/bash
# Run the Windows build of ffxii_recomp on macOS through Apple's Game
# Porting Toolkit (GPTK): Wine runs the exe, Rosetta 2 translates its
# x86-64 code, and D3DMetal turns its Direct3D 11 calls into Metal.
#
# This is not a native macOS build. The exe is the same one that runs on
# Windows; see tools/macos/README.md for what that means and how to set
# GPTK up. Nothing from GPTK or the game is bundled or downloaded here.
#
# Written for the bash 3.2 that ships with macOS: no associative arrays,
# no ${var,,}, no mapfile.

set -u

usage() {
  cat <<'EOF'
usage: tools/macos/run-gptk.sh --game-dir PATH [options] [-- RECOMP ARGS...]

  --game-dir PATH  folder of your own FFXII install (holds FFXII_TZA.vbf and
                   x64/FFXII_TZA.exe); also FFXII_GAME_DIR
  --recomp PATH    the Windows build, ffxii_recomp.exe; also FFXII_RECOMP_EXE
                   (default: build/ffxii_recomp.exe in this repository)
  --wine PATH      GPTK's wine64; also GPTK_WINE (default: searched, see below)
  --prefix PATH    Wine prefix (bottle) to use; also WINEPREFIX
                   (default: $HOME/Library/Application Support/ffxii-recomp/gptk-prefix)
  --hud            show Apple's Metal performance HUD (MTL_HUD_ENABLED=1)
  --log FILE       also write the recomp's output to FILE
  --check          check the setup, print what was found, and exit
  -h, --help       this text

Everything after -- goes to ffxii_recomp.exe unchanged (--fps 120, --mods-dir,
...). --renderer vulkan is refused: DXVK needs Vulkan features that no
macOS driver has, so the system D3D11 (D3DMetal here) is the only renderer.

wine64 is searched in GPTK_WINE, then PATH, then the Homebrew
game-porting-toolkit formula, then the Game Porting Toolkit app bundle.
EOF
}

say()  { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 2; }

script_dir=$(cd "$(dirname "$0")" && pwd)
repo_dir=$(cd "$script_dir/../.." && pwd)

game_dir=${FFXII_GAME_DIR:-}
recomp=${FFXII_RECOMP_EXE:-$repo_dir/build/ffxii_recomp.exe}
wine=${GPTK_WINE:-}
prefix=${WINEPREFIX:-$HOME/Library/Application Support/ffxii-recomp/gptk-prefix}
hud=0
log=
check_only=0

while [ $# -gt 0 ]; do
  case "$1" in
    --game-dir) [ $# -ge 2 ] || die "--game-dir needs a path"; game_dir=$2; shift 2 ;;
    --recomp)   [ $# -ge 2 ] || die "--recomp needs a path"; recomp=$2; shift 2 ;;
    --wine)     [ $# -ge 2 ] || die "--wine needs a path"; wine=$2; shift 2 ;;
    --prefix)   [ $# -ge 2 ] || die "--prefix needs a path"; prefix=$2; shift 2 ;;
    --log)      [ $# -ge 2 ] || die "--log needs a file"; log=$2; shift 2 ;;
    --hud)      hud=1; shift ;;
    --check)    check_only=1; shift ;;
    -h|--help)  usage; exit 0 ;;
    --)         shift; break ;;
    *)          usage >&2; die "unknown option: $1" ;;
  esac
done

prev=
for a in "$@"; do
  if [ "$prev" = --renderer ] && [ "$a" = vulkan ]; then
    die "--renderer vulkan does not work on macOS (DXVK needs Vulkan geometry shaders and robustness2, which MoltenVK and KosmicKrisp lack); leave it out to use D3DMetal"
  fi
  prev=$a
done

problems=0
problem() { printf 'problem: %s\n' "$*" >&2; problems=$((problems + 1)); }

# --- host --------------------------------------------------------------
os=$(uname -s)
if [ "$os" != Darwin ]; then
  [ "${FFXII_GPTK_ALLOW_NON_MAC:-0}" = 1 ] || die "this launcher is for macOS (uname says $os)"
  warn "not macOS ($os): FFXII_GPTK_ALLOW_NON_MAC=1, continuing for testing only"
else
  ver=$(sw_vers -productVersion 2>/dev/null || echo 0)
  major=${ver%%.*}
  say "macOS:    $ver ($(uname -m))"
  if [ "${major:-0}" -lt 14 ] 2>/dev/null; then
    problem "macOS $ver is older than 14 (Sonoma); current Game Porting Toolkit releases need 14 or later"
  fi
  if [ "$(uname -m)" = arm64 ]; then
    # Rosetta 2 runs the x86-64 wine64 and the exe. arch -x86_64 fails
    # with "Bad CPU type" when it is not installed.
    if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
      problem "Rosetta 2 is not installed: run  softwareupdate --install-rosetta --agree-to-license"
    else
      say "Rosetta:  installed"
    fi
  else
    warn "Intel Mac: D3DMetal in current GPTK releases is for Apple silicon; expect it not to work"
  fi
fi

# --- wine64 ------------------------------------------------------------
find_wine() {
  if [ -n "$wine" ]; then
    printf '%s\n' "$wine"; return
  fi
  if command -v wine64 >/dev/null 2>&1; then
    command -v wine64; return
  fi
  # Homebrew's game-porting-toolkit formula is an x86_64 build under the
  # Intel Homebrew prefix (/usr/local) on Apple silicon.
  for b in /usr/local/bin/brew /opt/homebrew/bin/brew; do
    if [ -x "$b" ]; then
      p=$("$b" --prefix game-porting-toolkit 2>/dev/null) || p=
      if [ -n "$p" ] && [ -x "$p/bin/wine64" ]; then
        printf '%s\n' "$p/bin/wine64"; return
      fi
    fi
  done
  for c in \
    "/usr/local/opt/game-porting-toolkit/bin/wine64" \
    "/Applications/Game Porting Toolkit.app/Contents/Resources/wine/bin/wine64"; do
    if [ -x "$c" ]; then printf '%s\n' "$c"; return; fi
  done
}

wine=$(find_wine)
if [ -z "$wine" ] || [ ! -x "$wine" ]; then
  problem "GPTK's wine64 not found; install Game Porting Toolkit (tools/macos/README.md) or pass --wine PATH"
  wine=
else
  say "wine64:   $wine"
  wine_root=$(cd "$(dirname "$wine")/.." && pwd)
  # D3DMetal comes from Apple's "Evaluation environment for Windows games"
  # DMG and is copied into the wine tree's lib folder (lib/external).
  d3dmetal=
  for d in "$wine_root/lib/external/D3DMetal.framework" "$wine_root/lib/external/libd3dshared.dylib"; do
    if [ -e "$d" ]; then d3dmetal=$d; break; fi
  done
  if [ -n "$d3dmetal" ]; then
    say "D3DMetal: $d3dmetal"
  else
    mounted=
    for v in /Volumes/*/redist/lib; do
      [ -d "$v/external" ] && mounted=$v && break
    done
    if [ -n "$mounted" ]; then
      problem "D3DMetal is not in $wine_root/lib/external; copy it from the mounted GPTK image:  ditto \"$mounted/\" \"$wine_root/lib/\""
    else
      problem "D3DMetal is not in $wine_root/lib/external; mount Apple's GPTK evaluation-environment DMG and copy its redist/lib into $wine_root/lib (tools/macos/README.md)"
    fi
  fi
fi

# --- recomp and game ---------------------------------------------------
if [ -f "$recomp" ]; then
  say "recomp:   $recomp"
else
  problem "ffxii_recomp.exe not found at $recomp; build it (README.md, Building) and copy it here or pass --recomp PATH"
fi

if [ -z "$game_dir" ]; then
  problem "no game folder: pass --game-dir PATH (the folder that holds FFXII_TZA.vbf)"
elif [ ! -f "$game_dir/FFXII_TZA.vbf" ] || [ ! -f "$game_dir/x64/FFXII_TZA.exe" ]; then
  problem "$game_dir does not hold FFXII_TZA.vbf and x64/FFXII_TZA.exe"
else
  game_dir=$(cd "$game_dir" && pwd)
  say "game:     $game_dir"
fi

say "prefix:   $prefix"

if [ "$problems" -gt 0 ]; then
  say "$problems problem(s) found."
  exit 1
fi
if [ "$check_only" = 1 ]; then
  say "setup looks complete."
  exit 0
fi

# --- run ---------------------------------------------------------------
export WINEPREFIX=$prefix
# Esync/msync: GPTK's wine uses them for the game's many waits.
export WINEESYNC=${WINEESYNC:-1}
export WINEMSYNC=${WINEMSYNC:-1}
export WINEDEBUG=${WINEDEBUG:--all}
[ "$hud" = 1 ] && export MTL_HUD_ENABLED=1

wineserver="$(dirname "$wine")/wineserver"
if [ ! -f "$prefix/system.reg" ]; then
  say "creating the Wine prefix (first run only)..."
  mkdir -p "$prefix" || die "cannot create $prefix"
  "$wine" wineboot --init >/dev/null 2>&1 || die "wineboot failed in $prefix"
  [ -x "$wineserver" ] && "$wineserver" -w
fi

# Wine maps the macOS root as drive Z:, and winepath converts a path.
to_win() {
  local w
  w=$("$(dirname "$wine")/winepath" -w "$1" 2>/dev/null) || w=
  if [ -z "$w" ]; then
    w="Z:$(printf '%s' "$1" | tr '/' '\\')"
  fi
  printf '%s\n' "$w"
}

win_game=$(to_win "$game_dir")
recomp_dir=$(cd "$(dirname "$recomp")" && pwd)
recomp_name=$(basename "$recomp")

# The Windows build is portable: it keeps its data (saves, settings) in
# data/ffxii beside the exe, so run it from its own folder.
cd "$recomp_dir" || die "cannot enter $recomp_dir"
say "starting: $recomp_name --game-dir $win_game $*"
if [ -n "$log" ]; then
  "$wine" "$recomp_name" --game-dir "$win_game" "$@" 2>&1 | tee "$log"
  exit "${PIPESTATUS[0]}"
fi
exec "$wine" "$recomp_name" --game-dir "$win_game" "$@"
