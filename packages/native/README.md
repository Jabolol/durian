# native

The fast half of durian, in C, Objective-C and Metal.

```mermaid
flowchart LR
  GA[game] --> KE[kernel] --> DU[durian]
  GA <--> ME[(memory)]
  DU --> GP[gpu] --> WI[window]
  DU --> VI[video] --> ME
  DU --> AU[audio] --> SP[speakers]
  ME --> GP

  classDef src fill:#dbeafe,stroke:#2563eb,color:#0b1324;
  classDef proc fill:#dcfce7,stroke:#16a34a,color:#0b1324;
  classDef out fill:#fae8ff,stroke:#c026d3,color:#0b1324;
  class GA,DU,ME src;
  class KE,GP,VI,AU proc;
  class WI,SP out;
```

> [!WARNING]
> The C code is built for an M4. For an older Mac, change `-mcpu` in
> `native.cabal`.

* [`kernel`](./cbits/kernel) runs the threads of the game.
* [`memory`](./cbits/memory) is the memory of the game.
* [`gpu`](./cbits/gpu) draws the frames.
* [`video`](./cbits/video) decodes the videos.
* [`audio`](./cbits/audio) mixes and plays the sound.
* [`window`](./cbits/window) shows the frames, reads the controls and measures
  the energy.
* [`host`](./cbits/host) is the Mac's side: threads, time and files.
* [`shaders`](./shaders) are durian's own Metal shaders.
* [`Native`](./src/Durian/Native) is all of this from Haskell.
