// Exports the Godot project (godot/) for the web into dist/.
//   node scripts/build.mjs           release export
//   node scripts/build.mjs --debug   debug export
// Godot 4.7.2 with web export templates is required. The binary is taken from $GODOT,
// otherwise `godot` on PATH (or the WinGet install on Windows).
import { execFileSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readdirSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findGodot } from './godot.mjs';
import { patchWeb } from './patch-web.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const debug = process.argv.includes('--debug');
const project = join(root, 'godot');
const dist = join(root, 'dist');

const godot = findGodot();
const run = (args) => execFileSync(godot, ['--headless', '--path', project, ...args], { stdio: 'inherit' });

// A fresh checkout has no .godot/ import cache yet; importing first makes the export reliable.
if (!existsSync(join(project, '.godot', 'imported'))) run(['--import']);

rmSync(dist, { recursive: true, force: true });
mkdirSync(dist, { recursive: true });
run([debug ? '--export-debug' : '--export-release', 'Web', join(dist, 'index.html')]);
if (!existsSync(join(dist, 'index.wasm'))) throw new Error('Godot export did not produce dist/index.wasm');
patchWeb(dist);

// Optional locally downloaded sound effects (see public/Assets/audio/README.md).
const audioSrc = join(root, 'public', 'Assets', 'audio');
if (existsSync(join(audioSrc, 'manifest.json'))) {
  const audioDst = join(dist, 'Assets', 'audio');
  mkdirSync(audioDst, { recursive: true });
  for (const f of readdirSync(audioSrc).filter((f) => /\.(json|mp3|wav|ogg)$/i.test(f) && f !== 'sources.json')) {
    copyFileSync(join(audioSrc, f), join(audioDst, f));
  }
}
console.log(`exported dist/ (${debug ? 'debug' : 'release'})`);
