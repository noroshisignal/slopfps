# SLOPSHOOTER

Browser-based arena FPS written in Rust and compiled to WebAssembly. The published site is just two files:

```text
dist/
├── index.html         markup, CSS and the wasm-bindgen loader inlined
└── slop_sim_bg.wasm   the whole game
```

## Architecture

```text
crates/slop-sim (Rust → WebAssembly)
├── lib.rs      entry point, DOM event wiring, requestAnimationFrame loop
├── game.rs     match flow, player, weapons, bots, pickups, effects, HUD
├── game/net.rs online rooms over PeerJS (host-authoritative protocol)
├── hub.rs      command center (profile / settings)
├── render.rs   WebGL2 renderer (PBR-style lighting, fog, ACES tonemapping)
├── scene.rs    scene graph, materials, point lights
├── mesh.rs     procedural geometry
├── world.rs    map, character and viewmodel construction
├── physics.rs  movement, collision, landing, bot steering, hit tests
├── audio.rs    Web Audio synthesized SFX (optional local samples)
├── profile.rs  localStorage profile
├── math.rs     vectors, quaternions, matrices
└── ui.rs       DOM helpers
```

`index.html` only holds the HUD/menu markup and styles. The only JavaScript library is PeerJS, loaded from a CDN for online play.

Online rooms (up to 6 players) use PeerJS Cloud for signaling and WebRTC data channels between players. The host is authoritative: guests send 30 Hz state snapshots, shots and ability events; the host resolves hits and damage and broadcasts world snapshots (`game/net.rs`).

## Requirements

- Rust stable with the `wasm32-unknown-unknown` target
- `wasm-pack` 0.13+
- Node.js 22+ (build script and local server only, no npm packages)

```powershell
rustup target add wasm32-unknown-unknown
cargo install wasm-pack
```

## Development

```powershell
npm run dev
```

Builds a debug wasm into `dist/` and serves it on http://localhost:5173. Open it over HTTP, not `file://`.

## Production build

```powershell
npm run build
npm run serve
```

## Tests

```powershell
npm test
```

## Sound assets

Sounds are synthesized by default. Optional CC0 Freesound samples can be downloaded with the script in `public/Assets/audio/`; when `manifest.json` exists there, the build copies it and the audio files to `dist/Assets/audio/`.

```powershell
./public/Assets/audio/download_freesound_assets.ps1
```

## GitHub Actions

Every push and pull request runs the Rust unit tests and the build. Pushes to `main` deploy `dist/` to GitHub Pages.
