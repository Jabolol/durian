# app

The SwiftUI side of durian: the library, the settings and the pause menu.

```mermaid
flowchart LR
  GA[(games)] --> LI[Library] --> GL[Gallery] --> PL[Player] --> DU[durian]
  SE[Settings] <--> CF[(config.toml)] --> DU
  SE --> ME[Menu] --> DU

  classDef src fill:#dbeafe,stroke:#2563eb,color:#0b1324;
  classDef proc fill:#dcfce7,stroke:#16a34a,color:#0b1324;
  classDef out fill:#fae8ff,stroke:#c026d3,color:#0b1324;
  class GA,CF src;
  class LI,GL,PL,SE,ME proc;
  class DU out;
```

> [!TIP]
> `make icon` compiles the icon again. It needs Xcode.

* [`Library`](./Sources/Durian/Library) finds the games.
* [`Gallery`](./Sources/Durian/Gallery) shows them.
* [`Player`](./Sources/Durian/Player) starts a game and reports a crash.
* [`Settings`](./Sources/Settings) edits the settings and the keys.
* [`Menu`](./Sources/Menu) is the pause menu inside a game.
* [`Durian.icon`](./Durian.icon) is the icon.
