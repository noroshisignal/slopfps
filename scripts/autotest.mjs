// Headless smoke test: starts a solo match, auto-aims at bots for 14 s and checks that the
// match ran (kills, damage) without script errors.  node scripts/autotest.mjs
import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findGodot } from './godot.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const project = join(root, 'godot');

const godot = findGodot();
if (!existsSync(join(project, '.godot', 'imported'))) {
  spawnSync(godot, ['--headless', '--path', project, '--import'], { stdio: 'inherit' });
}
const r = spawnSync(godot, ['--headless', '--path', project, '--', '--autotest'], { encoding: 'utf8', timeout: 120000 });
const out = `${r.stdout}\n${r.stderr}`;
process.stdout.write(out.split('\n').filter((l) => /autotest|SCRIPT ERROR|Parse Error/.test(l)).join('\n') + '\n');
const last = [...out.matchAll(/kills=(\d+) .*damage=(\d+)/g)].pop();
const failed = /SCRIPT ERROR|Parse Error/.test(out) || !last || Number(last[1]) < 1 || Number(last[2]) < 1;
if (failed) {
  console.error('autotest failed');
  process.exit(1);
}
console.log(`autotest passed: ${last[1]} kills, ${last[2]} damage`);
