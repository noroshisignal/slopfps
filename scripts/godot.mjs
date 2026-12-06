// Locates the Godot 4.7 editor binary: $GODOT, then the WinGet install on Windows, then `godot` on PATH.
import { existsSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

export function findGodot() {
  if (process.env.GODOT) return process.env.GODOT;
  if (process.platform === 'win32' && process.env.LOCALAPPDATA) {
    const pkgs = join(process.env.LOCALAPPDATA, 'Microsoft', 'WinGet', 'Packages');
    if (existsSync(pkgs)) {
      for (const d of readdirSync(pkgs).filter((d) => d.startsWith('GodotEngine.GodotEngine'))) {
        const exe = readdirSync(join(pkgs, d)).find((f) => /^Godot_v.*_win64_console\.exe$/.test(f));
        if (exe) return join(pkgs, d, exe);
      }
    }
  }
  return 'godot';
}
