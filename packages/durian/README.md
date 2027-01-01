# durian

The emulator. It starts a game and plays the part of the console's system.

```mermaid
flowchart LR
  GA[(game)] --> AP[App]
  CF[(config.toml)] --> AP
  AP --> EM[running game]
  EM -->|system calls| KE[Kernel]
  EM -->|requests| IP[Ipc] --> SE[Service]
  KE & SE --> NA[native]

  classDef src fill:#dbeafe,stroke:#2563eb,color:#0b1324;
  classDef proc fill:#dcfce7,stroke:#16a34a,color:#0b1324;
  classDef out fill:#fae8ff,stroke:#c026d3,color:#0b1324;
  class GA,CF src;
  class AP,KE,IP,SE proc;
  class EM,NA out;
```

> [!TIP]
> `--trace-services` prints the requests of the game, and `--trace-calls` its
> system calls.

* [`App`](./src/Durian/App) opens the game and follows the settings.
* [`Kernel`](./src/Durian/Kernel) answers system calls.
* [`Ipc`](./src/Durian/Ipc) carries requests to the services.
* [`Service`](./src/Durian/Service) is the system: files, graphics, sound,
  controllers, users and Miis.
