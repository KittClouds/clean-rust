# ORRÆNIX R01 · Phoenix R07 architecture

ORRÆNIX keeps the R05/R06 native Phoenix window, manuscript workspace, editor, Reader, graph renderer and layout machinery. The Workbench uses the existing Library provider event path to request ORRÆA projections. Runtime ownership is split between the local manuscript file workspace, Phoenix view state and the ORRÆA SQLite database.

```mermaid
flowchart LR
    S[Phoenix shell] -->|private stdio| W[ORRÆNIX workspace adapter]
    X[Authorized local MCP client] -->|host assigned session| W
    W --> F[ORRÆA Foundation]
    W --> R[ORRÆA Recall]
    W --> M[Living Mind]
    F --> D[(ORRÆA SQLite)]
    S --> P[Local manuscript files]
    S --> G[Phoenix renderer]
```

The initial release mode is an isolated fixture environment. Start with the integration report for measured behavior and the remaining Block IV acceptance cases.
