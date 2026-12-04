// Builds the site as two files: dist/index.html (markup, CSS and the wasm-bindgen
// glue inlined) and dist/slop_sim_bg.wasm.
//   node scripts/build.mjs          release build
//   node scripts/build.mjs --dev    debug build
import { execFileSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const dev = process.argv.includes('--dev');
const pkg = join(root, 'crates', 'slop-sim', 'pkg');
const dist = join(root, 'dist');

execFileSync(
  'wasm-pack',
  ['build', 'crates/slop-sim', '--target', 'no-modules', '--out-dir', 'pkg', '--out-name', 'slop_sim', '--no-typescript', '--no-pack', '--no-opt', dev ? '--dev' : '--release'],
  { cwd: root, stdio: 'inherit' },
);

const glue = readFileSync(join(pkg, 'slop_sim.js'), 'utf8').replace(/<\/script/gi, '<\\/script');
const page = readFileSync(join(root, 'index.html'), 'utf8');
const marker = '/*@@WASM_GLUE@@*/';
if (!page.includes(marker)) throw new Error(`index.html is missing ${marker}`);

rmSync(dist, { recursive: true, force: true });
mkdirSync(dist, { recursive: true });
writeFileSync(join(dist, 'index.html'), page.replace(marker, () => glue));
copyFileSync(join(pkg, 'slop_sim_bg.wasm'), join(dist, 'slop_sim_bg.wasm'));
// Optional locally downloaded sound effects (see public/Assets/audio/README.md).
const audioSrc = join(root, 'public', 'Assets', 'audio');
if (existsSync(join(audioSrc, 'manifest.json'))) {
  const audioDst = join(dist, 'Assets', 'audio');
  mkdirSync(audioDst, { recursive: true });
  for (const f of readdirSync(audioSrc).filter((f) => /\.(json|mp3|wav|ogg)$/i.test(f) && f !== 'sources.json')) {
    copyFileSync(join(audioSrc, f), join(audioDst, f));
  }
}
console.log(`built dist/index.html + dist/slop_sim_bg.wasm (${dev ? 'dev' : 'release'})`);
