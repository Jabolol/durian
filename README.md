# durian

A fast **Nintendo Switch** emulator for Apple Silicon Macs, written from scratch
in Haskell, C and Metal.

![](./assets/icon.png)

## development

You need macOS 26 or newer, the Xcode command line tools, and GHC 9.12.4 with
Cabal. [GHCup](https://www.haskell.org/ghcup/) installs the last two.

1. Clone the repository

```bash
git clone git@github.com:Jabolol/durian.git
cd durian
```

2. Build the app and open it

```bash
make run
```

3. Add a game to the library, or start it from the terminal

```bash
cabal run durian -- /path/to/game.dxci
```

A `.dxci` file is a game card image without encryption. Homebrew in the `.nro`
format works too.

The code is in [`packages`](./packages) and [`app`](./app).

> [!TIP]
> Change the controls with `⌘ ,` in the app or `Esc` in the game.

## features

* **Turns 60 fps into 120.** Between every two frames, durian draws the scene
  once more with the camera and the objects halfway. Motion looks twice as
  smooth, and it needs no mods.
* **No shader stutter.** New effects appear right away, even the first time you
  play. There is no cache to download or build first.
* **Native on Apple Silicon.** The game runs straight on your Mac's processor,
  and Metal draws every frame.
* **Just open a game.** There are no keys to find, no firmware to install and
  nothing to set up. Drop your games into the library and press play.

  ![](./assets/library.png)

* **Made for long flights.** An energy saving mode makes the battery last
  longer. The pause menu shows where the energy goes and how much time is left.

  ![](./assets/pause.png)

## disclaimer

durian is an independent project. It is not affiliated with Nintendo, and
Nintendo does not sponsor or approve it. Nintendo Switch is a trademark of
Nintendo. Game names and pictures belong to their owners.

* durian contains no keys, no firmware, no games and no Nintendo code.
* durian does not decrypt anything. It does not ask for keys, cannot use them
  and refuses encrypted games.
* This project does not explain how to copy or decrypt games, and it does not
  link to tools or sites that do. Please do not ask for this in the issues.
* durian is free and open source. There is no paid version and no early access.
* durian is not made for piracy. Use only games that you own, and follow the law
  of your country.

## license

This project is licensed under the MIT License. See the [LICENSE](./LICENSE)
file for details.
