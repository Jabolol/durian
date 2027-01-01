# packages

The parts of durian. Each arrow goes from a part to the one that uses it.

```mermaid
flowchart LR
  FO[format] --> NA[native]
  SH[shader] --> NA
  FO & SH & NA --> DU[durian]
  AP[app] --> DU

  classDef src fill:#dbeafe,stroke:#2563eb,color:#0b1324;
  classDef proc fill:#dcfce7,stroke:#16a34a,color:#0b1324;
  classDef out fill:#fae8ff,stroke:#c026d3,color:#0b1324;
  class FO,SH,NA proc;
  class AP src;
  class DU out;
```

* [`format`](./format) opens games and homebrew.
* [`shader`](./shader) translates the game's shaders for Metal.
* [`native`](./native) runs the game and shows its frames.
* [`durian`](./durian) is the emulator, with the system a game expects.
* [`app`](../app) holds the library and the pause menu.
