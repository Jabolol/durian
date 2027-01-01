# shader

Takes the shaders of a game and returns a library that Metal can load.

```mermaid
flowchart LR
  GC[(game shader)] --> GU[Guest] --> LO[Lower] --> GR[Graph]
  GR --> EM[Emit] --> AI[Air] --> ML[Metal library]
  GR --> SC[Script] --> SP[script]

  classDef src fill:#dbeafe,stroke:#2563eb,color:#0b1324;
  classDef proc fill:#dcfce7,stroke:#16a34a,color:#0b1324;
  classDef out fill:#fae8ff,stroke:#c026d3,color:#0b1324;
  class GC src;
  class GU,LO,GR,EM,AI,SC proc;
  class ML,SP out;
```

> [!WARNING]
> Tessellation, geometry and compute shaders are not supported. Some games may
> miss parts of the picture.

* [`Guest`](./src/Durian/Shader/Guest) reads the instructions of the game.
* [`Lower`](./src/Durian/Shader/Lower) turns them into simple operations.
* [`Ir`](./src/Durian/Shader/Ir) is the list of those operations.
* [`Graph`](./src/Durian/Shader/Graph) connects and simplifies them.
* [`Emit`](./src/Durian/Shader/Emit) picks the matching Metal instructions.
* [`Air`](./src/Durian/Shader/Air) writes the library.
* [`Script`](./src/Durian/Shader/Script) is a version that runs before Metal has
  compiled the library.
* [`Stage`](./src/Durian/Shader/Stage) puts a whole shader together.
