# SLOPSHOOTER

Browser-based arena FPS built with Godot 4.7 and exported to the web (WebAssembly + WebGL 2). It is a port of the single-file three.js version (v31).

## Architecture

```text
godot/
├── project.godot      Compatibility renderer, 120 Hz fixed simulation
├── main.tscn          root scene (scripts/game.gd)
├── export_presets.cfg "Web" preset (single-threaded, PeerJS in the HTML head)
├── fonts/             Noto Sans JP and Orbitron (SIL OFL 1.1, see fonts/OFL*.txt)
└── scripts/
    ├── game.gd         match flow, player movement, weapons, bots, pickups, abilities, online protocol
    ├── world.gd        maps (arena, jungle, city), collision, jump pads, pickups
    ├── actor.gd        character rigs, animation, ray hit tests
    ├── fx.gd           tracers, particles, shell casings, muzzle flashes
    ├── sfx.gd          Web Audio-style synthesized SFX rendered to buffers (optional samples)
    ├── ui.gd           HUD, menu, command center, pause, match end, touch controls
    ├── overlay.gd      screen-space effects, crosshair, scope, hit markers
    ├── net.gd          PeerJS bridge (JavaScriptBridge)
    ├── profile_store.gd localStorage / user:// profile
    ├── kit.gd          meshes, materials, fonts
    └── defs.gd         weapons, characters, maps and other constants
```

Online rooms (up to 6 players) use PeerJS Cloud for signaling and WebRTC data channels between players. PeerJS 1.5.5 is loaded from a CDN in the exported page. The host is authoritative: guests send 30 Hz state snapshots, shots and ability events; the host resolves hits and damage and broadcasts world snapshots. The packet format matches the three.js version.

## Requirements

- Godot 4.7.2 with the web export templates (Editor → Manage Export Templates)
- Node.js 22+ (build, test and local server scripts only; no npm packages)

The scripts use `$GODOT` if set, otherwise the WinGet install on Windows, otherwise `godot` on `PATH`.

```powershell
winget install GodotEngine.GodotEngine
```

## Development

Open `godot/project.godot` in the editor and press F5, or build and serve the web export:

```powershell
npm run dev
```

This exports a debug build into `dist/` and serves it on http://localhost:5173. Open it over HTTP, not `file://`. Online play needs HTTPS (or localhost) and an internet connection.

## Production build

```powershell
npm run build
npm run serve
```

## Tests

```powershell
npm test
```

Runs a headless solo match for 14 seconds with an auto-aiming player and fails on script errors or if no bot was hit.

## Sound assets

Sounds are synthesized by default. Optional CC0 Freesound samples can be downloaded with the script in `public/Assets/audio/`; when `manifest.json` exists there, the build copies it and the audio files to `dist/Assets/audio/`.

```powershell
./public/Assets/audio/download_freesound_assets.ps1
```

## GitHub Actions

Every push and pull request installs Godot, runs the headless smoke test and exports the web build. Pushes to `main` deploy `dist/` to GitHub Pages.
