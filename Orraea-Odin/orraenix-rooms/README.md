# orraenix-rooms (Odin)

The Evidence Ledger and Discovery Atlas rooms of the Odin notebook, over `orraea-memory`, which is imported and unchanged. Status: proposed / HOLD, reviewed by AI only.

It has the same two tools, the same answers and the same stored bytes as the ORRÆNIX program. The definition, the check that runs both, and the full description are in `program-infrastructure/orraenix-rooms-v01`.

```powershell
C:\orraenix-rooms\orraenix-rooms-odin.exe serve C:\orraenix-rooms\odin-notebook
```

`setup`, `revisions`, `export` and `import` take the same folder. Each call locks the store, opens it, and closes it again, so several sessions can share it. An entry took about 34 ms to add.
