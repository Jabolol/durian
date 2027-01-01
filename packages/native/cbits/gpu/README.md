# gpu

Reads the graphics commands of the game and draws its frames with Metal.

```mermaid
flowchart LR
  GC[(commands)] --> CO[command] --> DR[draw]
  SH[shader] & TE[texture] & PA[pass] --> DR
  DR --> ST[stream] --> PR[present] --> WI[window]
  ST --> TW[tween] --> PR

  classDef src fill:#dbeafe,stroke:#2563eb,color:#0b1324;
  classDef proc fill:#dcfce7,stroke:#16a34a,color:#0b1324;
  classDef out fill:#fae8ff,stroke:#c026d3,color:#0b1324;
  class GC src;
  class CO,DR,SH,TE,PA,ST,TW,PR proc;
  class WI out;
```

* [`command`](./command) reads the commands.
* [`draw`](./draw) prepares each draw.
* [`shader`](./shader) finds the shaders and pipelines.
* [`texture`](./texture) keeps the textures.
* [`pass`](./pass) opens, clears and closes the render targets.
* [`stream`](./stream) sends the work to Metal.
* [`tween`](./tween) draws the pictures between two frames.
* [`present`](./present) puts the pictures on the screen.
* [`memory`](./memory) is the GPU's view of the memory.
* [`metal`](./metal) holds the device, the buffers and the compiler.
