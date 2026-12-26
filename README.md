# Pennywise, Zifir, Kasvet and the Giant Spider

A single player mod for GTA 6 on PC. You turn into a creature: **Pennywise**, two clowns of our own (**Zifir** and **Kasvet**) or a **giant spider**. The clowns hide in manholes, lure people with money and pull them down into a sewer you can walk through.

*Türkçe anlatım aşağıda.*

| | |
|---|---|
| ![Pennywise](onizleme/pennywise.png) | ![Zifir](onizleme/zifir.png) |
| ![Kasvet](onizleme/kasvet.png) | ![Giant spider](onizleme/model.png) |
| ![Manhole](onizleme/rogar.png) | ![Cistern](onizleme/sarnic.png) |
| ![Hoard](onizleme/yigin.png) | ![Web between two trees](onizleme/ag-agac.png) |

These are renders from `model/preview.py`, not screenshots. Light and colours differ in the game, most of all in the sewer.

## Install

You need GTA 6 and the mod loader **VISE 0.9.10 or newer**. No game files are in this repository.

1. Close the game and its launcher.
2. Download this repository (Code > Download ZIP) and unpack it.
3. Copy `packages/giant_spider` into the `packages` folder beside `vise_core.dll`.
4. Copy everything inside `stream` into `mods/stream` beside `vise_core.dll`.
5. Start the game and press **F3**.

If something does not work, look for `giant_spider` in `vise.log`, beside `vise_core.dll`.

## Keys

| Key | What it does |
|---|---|
| F3 | Choose a creature, Enter to turn into it |
| F2 | Settings |
| F1 | Far camera on / off |
| Arrow keys or W/A/S/D | Move |

**As a clown**

| Key | What it does |
|---|---|
| G | Into a manhole, and out of it |
| Left mouse | In the manhole: pull somebody in |
| E | In the manhole: down into the sewer, and up again |
| N | Hold out money; hold N to leave it on the ground as bait |
| B | Let the red balloon go, or blow up a new one (Zifir and Kasvet) |

**As the spider**

| Key | What it does |
|---|---|
| Walk into a wall | Climb it |
| Space | Leap where the camera looks |
| Right mouse (hold) | Swing on a web |
| Ctrl | Hang on a thread |
| Left mouse | Bite |
| E | Wrap somebody up |
| G | Web trap, also between two trees or buildings |

## Two sounds from a film

The clown's greeting (`hello.wav`) and the creepy sound (`creep.wav`) were cut from a film and belong to its owners. The mod also works without them: delete them, or put your own files (WAV, 16 bit, mono, 44100 Hz) in their place in `packages/giant_spider/assets/sounds/`.

## Known problems

- After pulling people into the manhole a clown can stay in a sitting pose. Turning into something else with F3 puts it right.

## What is where

| Folder | What is in it |
|---|---|
| `packages/giant_spider` | The mod: Luau scripts and sounds |
| `stream` | The finished 3D models |
| `model` | Python scripts that make the models |
| `sounds` | Python scripts that make the sounds |
| `tests` | Tests that run without the game: `nvim -l tests/walk.lua` |

`model/build.py` needs a small model of the SuperGTA mod as a pattern for the file structure.

## Türkçe

GTA 6 PC için tek kişilik oyun modu. **Pennywise**, **Zifir**, **Kasvet** ya da **dev örümcek** olursun. Palyaçolar rögara saklanır, parayla insan çeker ve onları içinde gezilebilen kanalizasyona indirir.

**Kurulum**

1. Oyunu ve başlatıcıyı kapat. VISE 0.9.10 ya da yenisi kurulu olmalı.
2. Bu repoyu indir (Code > Download ZIP) ve bir klasöre çıkar.
3. `packages/giant_spider` klasörünü, `vise_core.dll` dosyasının yanındaki `packages` içine kopyala.
4. `stream` içindeki bütün klasörleri, aynı yerdeki `mods/stream` içine kopyala.
5. Oyunu aç, **F3** ile yaratığını seç, Enter'a bas. Ayarlar **F2**.

Palyaçonun selamı (`hello.wav`) ve ürkütücü ses (`creep.wav`) filmden kesildi, hakları filmin sahiplerine ait. Mod onlarsız da çalışır, istersen aynı adla kendi seslerini koyabilirsin.

## Credits

- Spider footsteps: "Giant Spider Walking" by dragon-studio. Spider bite: "Spider Attack 2" by yodguard. Most other sounds were made with [earshot](https://github.com/Leonxlnx/earshot).
- The sound of somebody being pulled into the manhole comes from a downloaded recording; its maker is not known.
- The structure of the model files follows a small model of SuperGTA by DannyMZ.

A fan project, free of charge. Pennywise and Grand Theft Auto belong to their owners, who have nothing to do with this mod.
