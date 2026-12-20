# Graph Render V2 · Odin Pass 3 Viewer

A small interactive Windows desktop view over the actual Odin `Brick_Engine_V2` and its WGPU HWND surface. It is separate from Phoenix R08 and does not route rendering through the Rust renderer.

## Build and launch

From this directory, run `./build.ps1`. It builds into `G:\orraea-odin-target\graph-render-v2-viewer`, then copies the executable, shaders, and WGPU runtime to `C:\orraea-odin-target\graph-render-v2-viewer` for local launch. Open `graph-render-v2-odin-viewer-r2.exe` from the C: folder.

By default it opens `C:\orraenix-data\graph-v2-lab\orraenix-live.phxg2`. Pass `--archive <path>` to load a different PHXG2 archive, or `--backend dx12` to select D3D12 instead of the default Vulkan backend.

## Controls

- Drag with the left mouse button to pan.
- Use the mouse wheel or `+` / `-` to zoom.
- Use arrow keys or `W A S D` to pan.
- Click `Cross-brick edges` or press `E` to toggle edges.
- Click `Fit scene` or press `R` to reset the view.
- Choose a 48, 96, or 192 MiB residency pool in the left panel.
- Press `Esc` to close.

The initial pool is the engine's compact 48 MiB tier. The viewer opens the small live archive by default; larger synthetic archives must be selected explicitly.
