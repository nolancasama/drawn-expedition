// Runs the Godot console binary with the given args. GODOT env var overrides discovery.
const { spawnSync } = require('child_process');
const fs = require('fs'); const path = require('path'); const os = require('os');
const candidates = [
  process.env.GODOT,
  path.join(os.homedir(), 'Downloads/godot462/Godot_v4.6.2-stable_win64_console.exe'),
  '/Applications/Godot.app/Contents/MacOS/Godot',
  'godot4', 'godot',
].filter(Boolean);
const bin = candidates.find(c => !c.includes('/') && !c.includes('\') ? true : fs.existsSync(c));
const r = spawnSync(bin, process.argv.slice(2), { stdio: 'inherit', cwd: path.join(__dirname, '..') });
process.exit(r.status ?? 1);
