<div align="center">

<img src="assets/banner.png" alt="GTA Vice City Stories 20th Anniversary Edition — Community Patches & Fixes" width="100%">

<br>

# GTA Vice City Stories 20th Anniversary Edition
### Community Patches & Fixes

[![Version](https://img.shields.io/badge/release-v2.1.2-FF2A85?style=for-the-badge)](https://github.com/ArchBWT/gta-vcs-20th-patches)
[![Builds](https://img.shields.io/badge/builds-x64__fast__fix2%20%7C%20Dec%2014-00D9FF?style=for-the-badge&labelColor=130F26)](#контрольные-суммы-и-резервные-копии)
[![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%2F%20Proton-2EEBA8?style=for-the-badge&labelColor=130F26)](#установка-на-windows)
[![License](https://img.shields.io/badge/license-MIT-FFC648?style=for-the-badge&labelColor=130F26)](LICENSE)

*Неофициальный кроссплатформенный набор бинарных исправлений, правок оружия/анимаций и конфигов в духе SilentPatch для PC-порта `re3`/`reVCS`.*

**[Windows](#-установка-на-windows)** • **[Возможности](#-что-включено)** • **[Linux / Proton](#-установка-на-linux--steamos--proton)** • **[Технические детали](#-технические-детали-under-the-hood)** • **[Steam Art](#-бонус-оформление-библиотеки-steam)** • **[English](#-english-quick-start)**

</div>

---

> **Важно:** Репозиторий **не содержит** игровых ассетов Rockstar (`gta3.img`, `weapon.dat`, аудио и т.д.). В комплекте идёт комьюнити-сборка **`x64_fast_fix2`** (`builds/x64_fast_fix2.zip`), которая автоматически обновляет релиз от 14 декабря (оригинал сохраняется в `gta_vcs.exe.bak`; при желании обновление можно пропустить флагом `-Skip x64-fast-fix2` / `--skip x64-fast-fix2`). Патчер модифицирует локальные файлы по точным сигнатурам и SHA-256 с предварительным созданием `.bak`-бэкапов.

---

## Установка на Windows

**Python не требуется** — скрипт `install.bat` запускает встроенный PowerShell (`install.ps1`, совместим с PowerShell 5.1 и 7+).

1. Скачайте релиз / архив (`Code → Download ZIP`) или клонируйте репозиторий:
   ```bat
   git clone https://github.com/ArchBWT/gta-vcs-20th-patches.git
   ```
2. **Закройте игру**, если она запущена.
3. Запустите **`install.bat`** двойным кликом.
   - Установщик сам найдёт папку с `gta_vcs.exe` (или откроет выбор папки), при наличии оригинальной сборки от 14 декабря автоматически обновит её до **`x64_fast_fix2`** (сохранив оригинал в `gta_vcs.exe.bak`), создаст `.bak`-бэкапы и установит все патчи.

### Полезные команды (CMD / PowerShell)

```bat
REM Установить всё, включая dxvk.conf (если используете DXVK на Windows)
install.bat -WithDxvk

REM Проверить статус всех патчей, конфигов и резервных копий
install.bat -Verify

REM Пробный запуск без записи на диск
install.bat -DryRun

REM Показать список всех патчей и ID
install.bat -List

REM Установить только выбранные патчи или пропустить ненужные
install.bat -Only corona-scale,psp-water,rain-camera-fix
install.bat -Skip draw-distance
REM Остаться на релизе от 14 декабря без установки x64_fast_fix2
install.bat -Skip x64-fast-fix2

REM Полностью откатить все изменения из .bak-бэкапов
install.bat -Restore
```

---

## Что включено

Патчер автоматически определяет вашу сборку `gta_vcs.exe` (**`x64_fast_fix2` от 16 декабря** или **релиз от 14 декабря**). Если у вас стоит релиз от 14 декабря, установщик **автоматически обновит `gta_vcs.exe` до `x64_fast_fix2`** из `builds/x64_fast_fix2.zip` (с сохранением бэкапа `gta_vcs.exe.bak`), чтобы заработали все исправления, включая `all-weapons-strafe` и `rain-camera-fix`.

### Обновление сборки

| ID | Компонент | Описание | Совместимость |
| :--- | :--- | :--- | :---: |
| `x64-fast-fix2` | **Обновление до `x64_fast_fix2` (16 дек.)** | Устанавливает комьюнити-сборку `x64_fast_fix2` из [`builds/x64_fast_fix2.zip`](builds/x64_fast_fix2.zip) поверх релиза от 14 декабря с сохранением `gta_vcs.exe.bak` и `gta_vcs.exe.fast_fix2.bak`. Пропускается через `--skip x64-fast-fix2` / `-Skip x64-fast-fix2`. | Авто для Dec 14 |

### Графика и погода

| ID | Патч | Описание | Совместимость |
| :--- | :--- | :--- | :---: |
| `corona-scale` | **Масштабирование бликов (SilentPatch #86)** | Исправляет баг RenderWare: блики солнца и мигалок больше не становятся крошечными и тусклыми на 1440p / 4K. | Все сборки |
| `psp-water` | **Фикс зелёной воды с PSP-фильтром** | Исправляет парсер `TIMECYCPSP.DAT`: колонки цвета воды больше не перезаписываются мусором при включённом `PSP Color Filter`. | Все сборки |
| `draw-distance` | **Дальность отрисовки 1.5×** | Увеличивает дистанцию спавна и прорисовки трафика, педов и объектов, уменьшая заметный pop-in перед камерой. | Все сборки |
| `light-trails` | **Ширина Light Trails** | Сужает горизонтальный шлейф фар и фонарей (`6.0× → 3.0×` на `x64_fast_fix2`, `6.5× → 3.5×` на Dec 14 Release). | Все сборки |
| `rain-camera-fix` | **Дождь 360° при вращении камеры** | Убирает отключение дождя при быстром повороте камеры, удерживает 35 полотен дождя в поле зрения и включает `CULLNONE` в ветке PSP/PS2-фильтра. | `x64_fast_fix2` |

### Управление и оружие

| ID | Патч | Описание | Совместимость |
| :--- | :--- | :--- | :---: |
| `aim-strafe` | **Стрейф `WASD` в прицеливании** | Разблокирует движение во все 4 стороны (`W/A/S/D`) вместо движения только вперёд при прицеливании и стрельбе. | Все сборки |
| `all-weapons-strafe` | **Стрейф и ПКМ для всего огнестрела** | Разблокирует прицеливание на ПКМ и 4-сторонний стрейф для всех стволов (AK47/Kruger, M16, Uzi, MP5, Python, дробовики, M249, Minigun, огнемёт, Skorpion), включая Rampage. Убирает «заморозку» ног в стоячих анимациях стрельбы и перезарядки. | `x64_fast_fix2` |
| `pistol-recoil` | **Плавная отдача Beretta (`colt45_fire` v2)** | Смягчает дёрганую отдачу пистолета в `Models/gta3.img` с сохранением удержания одной рукой (`UpperArm 13.9° → 4.9°`, `ForeArm 36.0° → 10.8°`, `Hand 25.2° → 8.8°`). Автоматически обновляет патч v1 → v2. | Все сборки |
| `skorpion-aim` | **Ровный Skorpion при беге** | Добавляет флаг `WEAPONFLAG_CANAIM_WITHARM` (`0x80`) в `Data/weapon.dat` (`28040 → 280C0`), как у Ingram и Beretta — убирает задирание ствола вниз во время бега. | Все сборки |
| `farewell-to-arms-gun-fix` | **Фикс пулемёта M249 в «Farewell To Arms»** | Исправляет баг `CPed::AttachPedToEntity`: не даёт вызову `SetPointGunAt(NULL)` затереть состояние `PED_SNIPER_MODE` (`0x0c → 0x16`), из-за чего в миссии Гонсалеса пулемёт в вертолёте не стрелял. | Все сборки |
| `burning-bridges-chess-fix` | **Фикс шахмат в катсцене «Burning Bridges»** | Восстанавливает отсутствующий вызов `RwMatrixUpdate` в callback'е 3D-скорости (`FrameUpdateCallBackWith3dVelocityExtractionNonSkinned`, `0x1403ec7d0`), из-за чего шахматный набор (`CS_ChessSet.dff`) отрисовывался под столом вместо поверхности в миссии «Burning Bridges» (`GON_C01`). | `x64_fast_fix2` |
| `paths-cleanup` | **Фикс целостности графа путей (`Data/maps/paths.ipl`)** | Исправляет 3 проверенные ошибки в `Data/maps/paths.ipl` с сохранением строгого 13-строчного формата групп RenderWare: узел авто в Ocean Beach (`Z = 0 → 147.863`, группа `221[8]`), разорванная связь моста Starfish Island (`next = -1 → 6`, группа `791[5]`) и дубликат внешнего пеш-узла в Little Haiti (группа `1648[6] →` нулевой padding). | Все сборки |
| `sensfix` *(ASI)* | **SensFix (`sensfix/sensfix.asi` + `dinput8.dll`)** | Нативный 64-битный ASI-плагин настройки чувствительности мыши (раздельно `Global` / `Aiming` / `Sniper` / соотношение `Y/X` 1:1) с пунктом прямо в **Настройки управления → Настройки мыши**, внутриигровым меню по `F9` и автосохранением в `sensfix.ini`. Для Steam/Proton добавить `WINEDLLOVERRIDES="dinput8=n,b"`. | `x64_fast_fix2` |

### Производительность и звук

| ID | Патч / Конфиг | Описание | Совместимость / По умолчанию |
| :--- | :--- | :--- | :---: |
| `exchange-gunshot-fix` | **Фикс выстрела в катсцене «The Exchange»** | Исправляет баг `cAudioManager::ProcessOneShotScriptObject`: инкрементирует `m_nCounter` для правого стереоканала (`SFX 0x3b`), чтобы `ProcessReleasingSounds` не обрывал правый канал снайперского выстрела через 1 кадр в миссии Диаза. | Все сборки |
| `alsoft` | **`alsoft.ini` (OpenAL Soft)** | `drivers = wasapi`, `hrtf = false`, `periods = 3`, `period_size = 512` — убирает треск и снижает задержку звука. | Win & Linux |
| `dxvk` | **`dxvk.conf` (DXVK)** | `16×` анизотропная фильтрация, `maxFrameLatency = 1`, `maxFrameRate = 58` (стабильная физика движка ≤ 60 FPS). | Linux (`--with-dxvk` на Win) |

---

## Установка на Linux / SteamOS / Proton

Требуется только стандартный **`python3`** (без сторонних зависимостей).

```bash
git clone https://github.com/ArchBWT/gta-vcs-20th-patches.git
cd gta-vcs-20th-patches
./install.sh
```

Скрипт автоматически просканирует префиксы Steam Proton (`~/.local/share/Steam/steamapps/compatdata/*/pfx/drive_c/...`) и Wine, при необходимости обновит `gta_vcs.exe` до **`x64_fast_fix2`**, сохранит `.bak`-бэкапы и установит патчи вместе с `alsoft.ini` и `dxvk.conf`.

### Полезные команды (Linux)

```bash
# Указать путь к игре вручную
./install.sh --game-dir "/path/to/GTA Vice City Stories 20th Anniversary Edition"

# Показать все доступные патчи и совместимость
./install.sh --list

# Проверить статус и SHA-256 установленных файлов
./install.sh --verify

# Пробный запуск без изменений
./install.sh --dry-run

# Выборочная установка / пропуск
./install.sh --only corona-scale,psp-water,all-weapons-strafe,rain-camera-fix
./install.sh --skip draw-distance

# Полный откат к оригинальным файлам
./install.sh --restore
```

### Рекомендуемые параметры запуска в Steam (Linux + Proton)

Чтобы настройки DXVK применялись даже после обновлений Proton:

```text
DXVK_CONFIG="d3d9.maxFrameRate=58;dxvk.maxFrameRate=58;dxgi.maxFrameRate=58;d3d9.samplerAnisotropy=16;d3d9.maxFrameLatency=1" %command%
```

> Физика и скрипты `re3`/`reVCS` работают стабильнее всего при FPS ≤ 60. Если у вас не 60 Hz VRR-дисплей, выставьте желаемый лимит до `60`.

---

## Технические детали (Under the Hood)

<details>
<summary><b>Раскрыть подробное описание бинарных хуков и исправлений (`x64_fast_fix2`)</b></summary>

<br>

- **`corona-scale` (`0x1407c6093` → `0x1403b3020`):**
  Заменяет константный размер блика `4.0f * size` на `((float)RsGlobal.maximumHeight * 4.0f / 448.0f) * size` (опорное разрешение PS2 448p).
- **`psp-water` (`0x140853f88` → `0x1403b3060`):**
  В парсере `TIMECYCPSP.DAT` обнуляет хвостовые поля и корректно сдвигает 17 столбцов данных, предотвращая порчу цвета воды.
- **`draw-distance` (`0x1405c7042` → `0x1403b30e0`):**
  Умножает базовую дистанцию появления/отрисовки на `1.5f` перед сохранением в переменные мира.
- **`light-trails` (`0x1407c5b6a`):**
  Перенаправляет загрузку горизонтального множителя ширины с `6.0f` (`0x140b261b4`) на `3.0f` (`0x140b261a0`).
- **`aim-strafe` (`0x1407ac79c`, `0x1407081bf`, `0x14070d837`, `0x1407ac652`, `0x1407ac4cf`):**
  Снимает принудительное обнуление боковой скорости и блокировку поворота/стрейфа в `PlayerControlZelda` и `CPed::CanStrafe`.
- **`all-weapons-strafe`:**
  1. `CPlayerPed::ProcessPlayerWeapon` (`0x1407b02eb` → `0x1403b3200`): проверка ПКМ использует `WEAPONFLAG_CANAIM` (`0x40`) вместо `WEAPONFLAG_CANAIM_WITHARM` (`0x80`), исключая снайперские винтовки (`slot == 8`).
  2. Оба вызова `CAnimBlendAssocGroup::CreateAssociations` (`0x1403da1b8`, до `RpClumpDestroy`, и `0x1403da4a0` → `0x1403b32c0`): один раз при загрузке IFP обнуляют `sequence` для `Root`, `Pelvis` и ног (`41..43`, `51..53`), сохраняя `Spine` (`nodeId=2`) и запекая в него относительный поворот стойки (`R_rel = conj(R_base)·R`, `D = conj(P)·R_rel·P`, `S' = D·S`, с компенсацией базового `Root = -90°` из `IDLE_stance`/`run_armed`), чтобы длинноствольное оружие целилось строго прямо у стоячих анимаций стрельбы (`0xd6`) и перезарядки (`0xd8`) только в группах огнестрела `0x0d..0x14` и `0x17`. Ближний бой, гранаты, снайперки, ракетомёт, BMX и анимации приседа не затрагиваются.
  3. `CWeapon::FireInstantHit` (`0x140930aeb`: `75 34 → eb 34`): отключает откат цели на направление кости `BONE_RIGHTHAND` при `CPedIK::GUN_POINTED_SUCCESSFULLY == 0`, чтобы пули всех стволов всегда летели точно в точку прицела, рассчитанную `0x14092e100` (аналогично `CWeapon::FireShotgun`).
- **`rain-camera-fix` (`CWeather::RenderRainStreaks`):**
  1. `0x140871c9c`: `76 05 → eb 05` — обходит отсечение `TheCamera.m_fCameraMovement > 1.75f` (среднее за 4 кадра).
  2. `0x140871e48` → `0x1403b33d0`: переносит 35 полотен дождя (`0x142546ed0`, шаг `0x1c`) обратно перед камерой (`fwd ∈ [0.5, 16.0]`, `side ∈ [-9.0, 9.0]`), обновляя и `curPos`, и базовую позицию. Используются только volatile-регистры Win64 (`rax, rcx, rdx, xmm0..xmm5`); при взгляде строго вверх/вниз (`fx² + fy² < 0.04`) перенос пропускается.
  3. `0x14087222a` → `0x1403b33b0`: принудительно выставляет `RwRenderStateSet(rwRENDERSTATECULLMODE, rwCULLMODECULLNONE)` перед отрисовкой дождя (исправляет пропуск в ветке PSP/PS2-фильтра).
- **`exchange-gunshot-fix` (`cAudioManager::ProcessOneShotScriptObject`):**
  На `x64_fast_fix2` (`0x14043987a` → `0x1403b3910`, 23 байта) и `Dec 14 Release` (`0x14003730b` → `0x1402f17e0`, 25 байт) перед вторым вызовом `AddSampleToRequestedQueue()` для правого стереоканала (`SFX 0x3b`, `pan = 127`) выдаётся новый `m_nCounter` из глобального счётчика (`0x140ccf2ae` / `0x1403aa62c`), аналогично `ProcessWeapon`. Это устраняет коллизию `(m_nEntityIndex, m_nCounter)` в `ProcessReleasingSounds`, из-за которой правый канал снайперского выстрела (`ADD_ONE_OFF_SOUND(..., 17)` в `DIA_C02`) обрывался на следующем кадре.
- **`farewell-to-arms-gun-fix` (`CPed::AttachPedToEntity`):**
  На `x64_fast_fix2` (`0x1407050ba` → `0x1403b3930`, 15 байт) и `Dec 14 Release` (`0x14016862b` → `0x1402f17d0`, 15 байт) хук перед вызовом `CPed::SetPointGunAt(NULL)` проверяет `this->m_nPedState == 0x0c` (`PED_SNIPER_MODE`) и пропускает вызов, чтобы он не перезаписывал состояние игрока на `PED_AIM_GUN` (`0x16`). В миссии «Farewell To Arms» (`GON_C04`, `ATTACH_CHAR_TO_CAR` с M249 `0x22`) игрок остаётся в `PED_SNIPER_MODE`, `CPlayerPed::ProcessControl` корректно вызывает `PlayerControlM16` → `CWeapon::FireM16_1stPerson` в режиме `MODE_HELICANNON_1STPERSON` (`0x2d`), а поведение для NPC и пассажиров в транспорте не меняется.
- **`pistol-recoil` (`Models/gta3.img` → `colt45.ifp`):**
  SLERP-масштабирование ключевых кадров `t = 0.5000` / `0.5333` от позы прицеливания `t = 0.4667` с сохранением единичной нормы кватернионов (`1.000000`):

  | Кость | Кадр | v1 | v2 (текущая) |
  | :--- | :---: | :---: | :---: |
  | `R UpperArm` | `t = 0.5000` (`0x307c`) | `13.85°` | **`4.85°`** |
  | `R ForeArm` | `t = 0.5000` (`0x31d8`) | `36.02°` | **`10.81°`** |
  | `R Hand` (пик) | `t = 0.5000` (`0x330c`) | `25.22°` | **`8.83°`** |
  | `R Hand` (возврат) | `t = 0.5333` (`0x3320`) | `12.61°` | **`4.41°`** |

- **`skorpion-aim` (`Data/weapon.dat`):**
  В строке `Skorpion` флаги изменены с `28040` на `280C0` (`+ WEAPONFLAG_CANAIM_WITHARM`), чтобы `CPedIK` компенсировал наклон корпуса вперёд при беге (`run_1armed`) при использовании `player_TEC_fire`.

</details>

---

## Бонус: оформление библиотеки Steam

В папке [`assets/steam-grid/`](assets/steam-grid/) лежит готовый набор графики для красивой страницы игры в Steam (всё, что нужно для Non-Steam ярлыка):

<div align="center">
  <img src="assets/cover.png" alt="GTA Vice City Stories Steam Grid Cover" width="70%">
</div>

| Файл | Назначение в Steam | Размер |
| :--- | :--- | :---: |
| [`hero.png`](assets/steam-grid/hero.png) | Фон страницы игры (Hero Banner) | `3840×1240` |
| [`logo.png`](assets/steam-grid/logo.png) | Прозрачный логотип поверх фона | `739×708` |
| [`grid.png`](assets/steam-grid/grid.png) | Горизонтальная обложка (Grid) | `920×430` |
| [`poster.png`](assets/steam-grid/poster.png) | Вертикальный постер в библиотеке | `600×900` |
| [`icon.png`](assets/steam-grid/icon.png) | Иконка ярлыка | `512×512` |

---

## Контрольные суммы и резервные копии

Существующие `.bak`-файлы **никогда не перезаписываются**. Перед записью патчер проверяет, что `gta_vcs.exe` не запущен, и записывает файлы атомарно.

| Файл / Сборка | Чистый SHA-256 | Бэкап |
| :--- | :--- | :--- |
| `gta_vcs.exe` (**`x64_fast_fix2`**, 16 дек.) | `e8805d4fbb57817c6f020e9368e079344eae70d9c0323878696f123d7b4f88b7` | `gta_vcs.exe.fast_fix2.bak` |
| `gta_vcs.exe` (**Dec 14 Release**) | `d16a43d5110f569f1c2b01daba7b0921e146a375d97525ae03c8c08f562fc947` | `gta_vcs.exe.bak` |
| `Models/gta3.img :: colt45.ifp` | `9c4a954142d5341f8cec75a1fe7d4f916db2cc5a153ce9808a796cc55299d88b` | `Models/gta3.img.bak` |
| `Data/weapon.dat` | `4ac9d8728379c97bae46b42c876f6ae79293818f785a94069c6c6a8f202d66da` | `Data/weapon.dat.bak` |

*После установки всех патчей `v2.1.2` на `x64_fast_fix2`:*
- `gta_vcs.exe`: `5f2fad49fe24eccd3981e2b9a45a0ea9428de0bee68e4c4fdf137dfaeb9e5214`
- `colt45.ifp`: `d0d06fe1e3ad37ff46dec7089c088b0c1c001b32f58632d7a9d240f8b8bb5b20`
- `Data/weapon.dat`: `206adc659f424329e6a564f7e9b9466085566628835ffca001a9f4a6a3e669c7`
- `Data/maps/paths.ipl`: `702d26c860a08d807731f055c085a8e66834d543fe29f1983f2299d1f8225903`

---

## Changelog

### v2.1.5
- Добавлен нативный 64-битный ASI-плагин **`sensfix.asi`** + минимальный прокси-загрузчик **`dinput8.dll`** ([`sensfix/`](sensfix/), сборка из исходников через `clang` + `lld-link` без зависимостей CRT):
  - Раздельная настройка чувствительности мыши: `global`, `aiming` (1-е лицо / ПКМ), `aiming_sniper` (снайперка / ракетница / камера) и выравнивание осей `y_ratio` (`1:1` вместо стоковых `0.0025` / `0.0030`).
  - Нативный пункт в меню паузы **Настройки → Настройки управления → Настройки мыши** (`MENUACTION_CFO_DYNAMIC`, Enter — выбор параметра, ←/→ — регулировка с автосохранением в `sensfix.ini`).
  - Внутриигровое меню по **`F9`** и быстрые хоткеи `1`/`2`/`3`/`4` + `↑`/`↓`, `F10` (перезагрузка `sensfix.ini`) с HUD-уведомлениями через `CHud::SetHelpMessage`.

### v2.1.4
- Добавлен патч **`paths-cleanup`** (для `Data/maps/paths.ipl`): исправлены 3 проверенные ошибки графа путей с сохранением строгого 13-строчного формата групп RenderWare (`CFileLoader::LoadScene` / `CPathFind::StoreNodeInfoCar`): автомобильный узел в Ocean Beach с `Z = 0` (`→ 147.863`, группа `221[8]`), разорванный сегмент моста Starfish Island (`next = -1 → 6`, группа `791[5]`) и дублирующийся внешний пешеходный узел в Little Haiti (группа `1648[6]`, заменён на стандартный `NodeTypeNull`-padding).
- В `patcher.py` и `install.ps1` добавлена поддержка списков замен (`replacements`) для `data_patches` с сохранением полной обратной совместимости.

### v2.1.3
- Добавлен патч **`burning-bridges-chess-fix`** (для `x64_fast_fix2`): исправлена позиция шахматного набора в катсцене миссии «Burning Bridges» (`GON_C01`) — восстанавливается вызов `RwMatrixUpdate` в `FrameUpdateCallBackWith3dVelocityExtractionNonSkinned` (`0x1403ec7d0`), который отсутствовал и вызывал отрисовку `CS_ChessSet.dff` под столом.

### v2.1.2
- Добавлен патч **`farewell-to-arms-gun-fix`** (для `x64_fast_fix2` и `Dec 14 Release`): исправлено отсутствие стрельбы из пулемёта M249 в миссии Гонсалеса «Farewell To Arms» (`CPed::AttachPedToEntity` больше не затирает `PED_SNIPER_MODE` на `PED_AIM_GUN`).

### v2.1.1
- Добавлен патч **`exchange-gunshot-fix`** (для `x64_fast_fix2` и `Dec 14 Release`): исправлено обрывание правого стереоканала (`SFX 0x3b`) снайперского выстрела в катсцене миссии Диаза «The Exchange» (`cAudioManager::ProcessOneShotScriptObject`).

### v2.1.0
- В репозиторий включена чистая комьюнити-сборка **`x64_fast_fix2`** ([`builds/x64_fast_fix2.zip`](builds/x64_fast_fix2.zip), ~2.6 МиБ) с ID **`x64-fast-fix2`** — теперь установщик на Windows и Linux автоматически обновляет оригинальный релиз от 14 декабря до `x64_fast_fix2` (сохраняя `gta_vcs.exe.bak` и `gta_vcs.exe.fast_fix2.bak`; при необходимости можно пропустить через `--skip x64-fast-fix2` / `-Skip x64-fast-fix2`).
- Исправлен 90° поворот ствола влево у двуручного оружия в `all-weapons-strafe` (компенсация базового `Root = -90°` из `IDLE_stance`/`run_armed`).
- Исправлено совпадение попаданий с точкой прицела в `CWeapon::FireInstantHit` (`0x140930aeb`: отключён откат на `BONE_RIGHTHAND`).

### v2.0.0
- Добавлена полная поддержка сборки **`x64_fast_fix2` (16 декабря)** с автоопределением и безопасным сохранением `Dec 14 Release`.
- Добавлен патч **`all-weapons-strafe`**: ПКМ-прицеливание и 4-сторонний стрейф для всего огнестрела + снятие «заморозки» ног в анимациях стрельбы и перезарядки (включая Rampage).
- Добавлен патч **`rain-camera-fix`**: дождь больше не пропадает при вращении камеры на 360° (убрана отсечка по скорости, перенос полотен в поле зрения, `CULLNONE` в ветке PSP/PS2).
- Обновлён **`pistol-recoil` → v2**: мягкая отдача Beretta (~3× тише рывок) с автоматическим апгрейдом v1 → v2.
- Добавлен **`skorpion-aim`**: исправлен наклон Skorpion вниз при беге (`Data/weapon.dat`: `28040 → 280C0`).
- Добавлены оформление репозитория и набор обложек Steam Library (`assets/steam-grid/`).

### v1.0.0
- Первый релиз: `corona-scale`, `psp-water`, `draw-distance`, `light-trails`, `aim-strafe`, `pistol-recoil` (v1), `alsoft.ini` и `dxvk.conf` для `Dec 14 Release`.

---

## English Quick Start

Cross-platform binary patches, animation/weapon fixes, and audio/DXVK configs for **GTA Vice City Stories 20th Anniversary Edition** (no copyrighted Rockstar assets included; bundles the community `x64_fast_fix2` build in `builds/x64_fast_fix2.zip`). Automatically upgrades **Dec 14 Release** to **`x64_fast_fix2` (Dec 16)** while preserving `gta_vcs.exe.bak` (pass `-Skip x64-fast-fix2` / `--skip x64-fast-fix2` to stay on Dec 14).

- **Windows (no Python required):** Double-click `install.bat`, or run `install.bat -Verify` / `install.bat -Restore` / `install.bat -WithDxvk` / `install.bat -List`.
- **Linux / SteamOS / Proton (Python 3 stdlib):** Run `./install.sh` (auto-detects Steam `compatdata` folders). Run `./install.sh --list`, `--verify`, or `--restore`.
- **Key v2.0.0 fixes:** SilentPatch-style corona scaling, PSP filter green water fix, 1.5× draw distance, slimmer light trails, 4-way aiming/strafing for **all firearms** (with upper-body-only standing fire/reload animations), softer one-handed Beretta recoil (v2), level Skorpion aim while running, and 360° rain camera wrapping + `CULLNONE`.
