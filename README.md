# SLOPSHOOTER

Browser-based arena FPS. The rendering and browser integrations stay in JavaScript; the deterministic simulation core is implemented in Rust and compiled to WebAssembly.

## Architecture

```text
Browser
├── JavaScript
│   ├── Three.js rendering, camera and character animation
│   ├── HUD, menu, input and settings
│   ├── Web Audio and local sound assets
│   └── PeerJS room / network transport
│
└── WebAssembly
    └── crates/slop-sim (Rust)
        ├── player acceleration and movement integration
        ├── gravity, stage boundaries and obstacle collision
        ├── platform / rooftop landing resolution
        ├── bot steering
        └── player hitbox and headshot tests
```

WASM is deliberately called once per simulation step, rather than crossing the JS/WASM boundary for every scalar calculation. The browser remains responsible for WebGL, DOM, audio, input devices and WebRTC.

## Requirements

- Rust stable and Cargo
- `wasm32-unknown-unknown` Rust target
- `wasm-pack`
- Node.js 22.12+ and npm

### Install the WebAssembly toolchain

```powershell
rustup update stable
rustup target add wasm32-unknown-unknown
cargo install wasm-pack
```

### Install JavaScript tools

```powershell
npm install
```

### Run development server

```powershell
npm run dev
```

`npm run dev` compiles the Rust crate in development mode before starting Vite. Open the local URL printed by Vite. Do not open `index.html` through `file://`, because browser module and audio fetches require HTTP.

### Production build

```powershell
npm run build
npm run preview
```

The production build compiles `crates/slop-sim` to WebAssembly and bundles the browser client into `dist/`.

### Tests

```powershell
npm run check:js
npm run check:rust
```

Rust unit tests cover movement acceleration, rooftop landing, stage boundaries, obstacle collision, head/body hit detection and bot steering.

## Sound assets

Optional CC0 Freesound assets and the downloader are kept in `public/Assets/audio/`. Run the PowerShell downloader there to populate local MP3 files. API keys and downloaded audio are intentionally excluded from Git. The existing SFXMint URL fallbacks remain available if no local files are present.

```powershell
./public/Assets/audio/download_freesound_assets.ps1
```

## Migration notes

This is a staged migration, not a source-to-source conversion of HTML into Rust. Simulation code has moved into `slop-sim`; rendering, networking and browser APIs remain in JavaScript because those APIs are native to the browser environment. The JavaScript physics fallback is retained for graceful startup if the WASM module cannot initialize, and prints the reason to the console.

## GitHub Actions

Every push and pull request runs Rust formatting, native Rust unit tests, a WebAssembly build and a Vite production build.