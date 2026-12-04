# SLOPSHOOTER

A browser-based arena FPS with a Rust/WebAssembly simulation core and a Three.js client.

The original single-file game is split into source modules while preserving the browser rendering, input, audio, profile, and multiplayer layers. Simulation-heavy numeric work moves to Rust; browser APIs stay in JavaScript.

## Migration scope

| Area | Implementation |
|---|---|
| Player horizontal acceleration and friction | Rust/WASM |
| Gravity integration | Rust/WASM |
| Arena bounds and obstacle collision | Rust/WASM |
| Horizontal actor movement resolution | Rust/WASM |
| Rooftop/platform landing | Rust/WASM |
| Actor ray-hit and head/body classification | Rust/WASM |
| Bot steering and knockback drag | Rust/WASM |
| Weapon fire intervals and base damage | Rust/WASM |
| Shield damage multiplier | Rust/WASM |
| Three.js rendering, camera, character animation | JavaScript |
| Keyboard, mouse, touch, gamepad | JavaScript |
| Jetpack, air brake, cooldown UI and effects | JavaScript orchestration + Rust movement primitives |
| Online authority and PeerJS transport | JavaScript orchestration + Rust combat primitives |
| Audio, profile, settings, match flow and rematch | JavaScript |

This is an incremental hybrid port, not a mechanical HTML-to-Rust translation. High-level orchestration and browser state remain in JavaScript. A JS fallback remains available if the WASM package has not been built.

## Project layout

```text
slopshooter/
├── index.html
├── legacy/SLOPSHOOTER_v16.html
├── package.json
├── Cargo.toml
├── rust-toolchain.toml
├── crates/slop-sim/
│   └── src/
│       ├── lib.rs
│       ├── movement.rs
│       ├── geometry.rs
│       ├── combat.rs
│       └── bot.rs
├── src/
│   ├── main.js
│   ├── style.css
│   └── runtime/wasm.js
├── Assets/audio/
│   ├── download_freesound_assets.py
│   ├── download_freesound_assets.ps1
│   ├── sources.json
│   └── LICENSES.md
├── scripts/
│   ├── build-wasm.ps1
│   ├── build-wasm.sh
│   ├── serve.ps1
│   ├── serve.sh
│   ├── push.ps1
│   └── push.sh
└── .github/workflows/ci.yml
```

## Requirements

- Rust stable
- `wasm32-unknown-unknown`
- `wasm-pack`
- Node.js 22 or later
- Python 3
- Git

Install the Rust target and WASM build tool:

```powershell
rustup toolchain install stable --component rustfmt
rustup target add wasm32-unknown-unknown
cargo install wasm-pack --locked
```

## Build WebAssembly

Windows PowerShell:

```powershell
.\scripts\build-wasm.ps1
```

Linux/macOS:

```bash
./scripts/build-wasm.sh
```

This generates `pkg/slop_sim.js` and `pkg/slop_sim_bg.wasm`. Generated files are ignored by Git. GitHub Actions builds WASM for every push and pull request and uploads the package as an artifact.

## Run locally

Build WASM first, then serve over HTTP. Do not open `index.html` through `file://`.

```powershell
.\scripts\serve.ps1
```

or:

```bash
./scripts/serve.sh
```

Open http://localhost:8000.

Without `pkg/`, the client logs a warning and uses its JavaScript simulation fallback.

## Validate

```powershell
cargo fmt --all
cargo test --workspace
npm run check
.\scripts\build-wasm.ps1
```

CI performs Rust formatting, unit tests, a release WASM build, and JavaScript syntax checks.

## Audio assets

`Assets/audio/` contains the Freesound CC0 downloader, source metadata, and license notes. Downloaded files and generated manifests are local and ignored by Git.

```powershell
.\Assets\audio\download_freesound_assets.ps1
```

The script prompts for a Freesound API key. Never commit API keys or private tokens. Review each sound's license metadata before redistribution.

## Profile compatibility

The profile key remains `slopshooter_profile_v1`. The earlier `neon_overdrive_profile_v1` key is still read as a migration fallback. Identity, sensitivity, sniper sensitivity, volume, selected map, and graphics settings remain browser-side.

## Push this source to GitHub

Target repository: https://github.com/noroshisignal/slopfps.git, branch `main`.

After extracting the project archive, run:

```powershell
.\scripts\push.ps1
```

The script clones the existing `main` branch, copies this source tree, creates a commit, and pushes it. It uses your normal Git HTTPS credential setup; no token is stored in the project. If needed, authenticate first with Git Credential Manager or `gh auth login`.

Linux/macOS:

```bash
./scripts/push.sh
```

The push script accepts an alternate repository URL.