# SensFix ASI Plugin (`gta_vcs.exe` `x64_fast_fix2`)

Native 64-bit `.asi` mouse sensitivity plugin + minimal zero-CRT `dinput8.dll` ASI loader for **GTA Vice City Stories 20th Anniversary Edition** (`x64_fast_fix2`).

## Installation

1. Copy `dinput8.dll`, `sensfix.asi`, and `sensfix.ini` into your game directory (next to `gta_vcs.exe`).
2. **Linux / SteamOS (Proton):** add `WINEDLLOVERRIDES="dinput8=n,b"` to Steam Launch Options:
   ```text
   WINEDLLOVERRIDES="dinput8=n,b" DXVK_CONFIG="d3d9.maxFrameRate=58;dxvk.maxFrameRate=58;dxgi.maxFrameRate=58;d3d9.samplerAnisotropy=16;d3d9.maxFrameLatency=1" %command%
   ```
3. Launch the game — `sensfix.log` will appear in the game folder showing `status: OK (attached to x64_fast_fix2, Pause Menu + F9 ready)`.

## In-Game Configuration

- **Pause Menu:** **Options → Controller Setup → Mouse Settings** (`SENSFIX: GLOBAL 1.000` — press **Enter/Click** to cycle `GLOBAL` / `AIMING` / `SNIPER` / `Y/X` / `STEP`, **Left/Right** or mouse wheel to adjust).
- **Live HUD Menu (`F9`):** press `F9` during gameplay (`Up/Down` select, `Left/Right` adjust, `F9`/`Esc` close).
- **Quick Hotkeys:** hold `1`/`2`/`3`/`4` + `Up`/`Down` (or `Num+`/`Num-`) to adjust `Global` / `Aiming` / `Sniper` / `Y/X`; press `F10` to reload `sensfix.ini`.

All changes apply immediately and auto-save to `sensfix.ini`.

## Building from Source (Linux)

Requires `clang`, `lld-link`, and `llvm-dlltool`:

```bash
./build.sh
```
