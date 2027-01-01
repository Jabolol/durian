# format

Opens a `.dxci` or `.nro` file and hands out what is inside.

```mermaid
flowchart LR
  DX[(.dxci)] --> IM[Image]
  IM --> PR[Program] --> CO[code]
  IM --> RO[RomFs] --> FI[files]
  IM --> CN[Control] --> TI[title and icon]
  NR[(.nro)] --> PR

  classDef src fill:#dbeafe,stroke:#2563eb,color:#0b1324;
  classDef proc fill:#dcfce7,stroke:#16a34a,color:#0b1324;
  classDef out fill:#fae8ff,stroke:#c026d3,color:#0b1324;
  class DX,NR src;
  class IM,PR,RO,CN proc;
  class CO,FI,TI out;
```

> [!NOTE]
> Encrypted files are refused.

* [`Image`](./src/Durian/Format/Image.hs) is a whole game, with its updates and
  add-ons.
* [`Program`](./src/Durian/Format/Program.hs) is the code to run.
* [`RomFs`](./src/Durian/Format/RomFs.hs) is the game's file system.
* [`Control`](./src/Durian/Format/Control.hs) is the title, publisher, version
  and icon.
* [`Parser`](./src/Durian/Format/Parser.hs) reads bytes and reports damage.
