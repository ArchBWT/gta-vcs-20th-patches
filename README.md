# GTA Vice City Stories 20th Anniversary Edition — Community Patches & Fixes

Кроссплатформенный (Windows & Linux / SteamOS / Proton) набор бинарных патчей, исправлений анимации и оптимизационных конфигов для **GTA Vice City Stories 20th Anniversary Edition** (`re3` / `reVCS` PC-порт).

> Репозиторий **не содержит** оригинальных или защищённых авторским правом файлов игры (`gta_vcs.exe`, `gta3.img` и т.д.). Патчер модифицирует ваши локальные файлы с предварительным созданием `.bak`-бэкапов.

---

## Что включено

| ID | Компонент | Что исправляет |
|---|---|---|
| `corona-scale` | **Масштабирование бликов (SilentPatch #86)** | Исправляет древний баг движка RenderWare: блики солнца и мигалок больше не становятся крошечными и тусклыми на 1440p / 4K. |
| `psp-water` | **Фикс зелёной воды с фильтром PSP** | Исправляет парсер `TIMECYCPSP.DAT`: колонки цвета воды больше не перезаписываются мусором при включённом `PSP Color Filter`. |
| `draw-distance` | **Увеличенная дальность отрисовки (1.5x)** | Увеличивает множитель дальности появления и отрисовки трафика, педов и объектов, уменьшая pop-in перед камерой. |
| `light-trails` | **Корректная ширина Light Trails** | Сужает горизонтальный шлейф фар и фонарей с `6.5x` до `3.5x`. |
| `aim-strafe` | **WASD и стрейф в прицеливании** | Разблокирует движение во все 4 стороны (`W/A/S/D`) при прицеливании и стрельбе от третьего лица. |
| `pistol-recoil` | **Плавная отдача Beretta (`colt45_fire`)** | Заменяет дёрганую анимацию отдачи пистолета в `Models/gta3.img` на плавную стрельбу с одной руки без рывков. |
| `alsoft` | **OpenAL Soft (`alsoft.ini`)** | Низкая задержка звука и устранение треска (`drivers = wasapi`, `hrtf = false`, `periods = 3`, `period_size = 512`). |
| `dxvk` | **DXVK (`dxvk.conf`)** | 16x анизотропная фильтрация, `maxFrameLatency = 1`, `maxFrameRate = 58` (на Linux/Proton по умолчанию, на Windows через `--with-dxvk` / `-WithDxvk`). |

---

## Установка на Windows (Python не требуется)

1. Скачайте репозиторий (`Code -> Download ZIP` или `git clone`) и распакуйте архив.
2. **Закройте игру**, если она запущена.
3. Запустите **`install.bat`** двойным кликом (или положите файлы в папку с игрой / выберите папку при запросе).
   - Скрипт сам найдёт папку с `gta_vcs.exe` (или попросит указать её), проверит SHA-256 контрольные суммы, создаст бэкапы `gta_vcs.exe.bak` и `Models\gta3.img.bak` и применит все улучшения.

### Примеры команд в PowerShell / CMD (Windows)
```bat
REM Установить все патчи (+ dxvk.conf, если используете DXVK на Windows)
install.bat -WithDxvk

REM Проверить статус установленных патчей и бэкапов
install.bat -Verify

REM Откатить все изменения из .bak бэкапов
install.bat -Restore

REM Установить только выбранные патчи
install.bat -Only corona-scale,psp-water,draw-distance
```

*(Если на Windows установлен Python 3, также можно использовать `python patcher.py` с теми же флагами `--verify`, `--restore`, `--only`.)*

---

## Установка на Linux / SteamOS / Proton

Требуется только стандартный `python3` (дополнительные пакеты не нужны).

```bash
git clone https://github.com/ArchBWT/gta-vcs-20th-patches.git
cd gta-vcs-20th-patches
./install.sh
```

Скрипт автоматически просканирует префиксы Steam Proton (`~/.local/share/Steam/steamapps/compatdata/*/pfx/drive_c/...`) и текущую директорию, создаст бэкапы `.bak` и установит патчи вместе с `alsoft.ini` и `dxvk.conf`.

### Полезные команды (Linux)
```bash
# Указать путь к папке игры вручную
./install.sh --game-dir "/path/to/GTA Vice City Stories 20th Anniversary Edition"

# Показать список всех патчей
./install.sh --list

# Проверить статус патчей и хеши
./install.sh --verify

# Пробный запуск без записи на диск
./install.sh --dry-run

# Выборочная установка или пропуск отдельных патчей
./install.sh --only corona-scale,psp-water
./install.sh --skip draw-distance

# Полный откат к оригинальным файлам
./install.sh --restore
```

### Рекомендуемые параметры запуска в Steam (Linux + Proton)
Чтобы DXVK гарантированно подхватил настройки из `dxvk.conf` даже при обновлении Proton:
```text
DXVK_CONFIG="d3d9.maxFrameRate=58;dxvk.maxFrameRate=58;dxgi.maxFrameRate=58;d3d9.samplerAnisotropy=16;d3d9.maxFrameLatency=1" %command%
```
*(Если у вас не VRR-монитор 60Hz, измените `58` на желаемый лимит FPS ≤ 60 — физика движка работает стабильнее всего до 60 FPS.)*

---

## Безопасность и откат

- Перед первой модификацией создаются резервные копии `gta_vcs.exe.bak` и `Models/gta3.img.bak`. Существующие `.bak`-файлы **никогда не перезаписываются**.
- Патчер проверяет точные SHA-256 и байтовые сигнатуры перед записью и отказывается запускаться, если `gta_vcs.exe` сейчас запущен.
- Целевой бинарник: `gta_vcs.exe` (чистый SHA-256: `d16a43d5110f569f1c2b01daba7b0921e146a375d97525ae03c8c08f562fc947`).

---

## English Quick Start

Cross-platform binary patches, recoil fix, and audio/DXVK configs for **GTA Vice City Stories 20th Anniversary Edition** (no game files included).

- **Windows (no Python needed):** Double-click `install.bat`, or run `install.bat -Verify` / `install.bat -Restore` / `install.bat -WithDxvk`.
- **Linux / SteamOS / Proton:** Run `./install.sh` (requires Python 3; auto-detects Steam `compatdata` folders). Run `./install.sh --list` for all flags and patch IDs.
