// Post-export fix for Godot's web runtime (index.js).
//   node scripts/patch-web.mjs <export dir>
// Godot asks Emscripten for explicit swap control, so without OffscreenCanvas Emscripten
// renders every frame into an offscreen framebuffer and blits it to the canvas on commit.
// That blit starts with gl.getParameter(), a synchronous round trip that stalls the main
// thread until the GPU has finished the whole frame (measured ~18 ms/frame at 1440p, which
// capped the game around 45-70 fps while the three.js original ran at 170-240).
// Rendering straight into the canvas's default framebuffer removes the copy and the stall;
// the browser presents the canvas after each animation frame on its own.
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const FROM = 'if(contextAttributes.explicitSwapControl&&!contextAttributes.renderViaOffscreenBackBuffer){contextAttributes.renderViaOffscreenBackBuffer=true}';
const TO = 'contextAttributes.explicitSwapControl=0;contextAttributes.renderViaOffscreenBackBuffer=0;';

export function patchWeb(dir) {
  const file = join(dir, 'index.js');
  const src = readFileSync(file, 'utf8');
  if (src.includes(TO)) return;
  if (!src.includes(FROM)) throw new Error('patch-web: Emscripten context code not found in ' + file);
  writeFileSync(file, src.replace(FROM, TO));
  console.log('patch-web: direct-to-canvas rendering enabled');
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) patchWeb(process.argv[2] || 'dist');
