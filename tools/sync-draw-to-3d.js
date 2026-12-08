// Vendors the shared draw-to-3d Godot addon into addons/draw_to_3d.
// Never edit the vendored copy: fix the module (Apps/draw-to-3d), then re-run this.
// Usage: node tools/sync-draw-to-3d.js [path-to-draw-to-3d]
const fs = require('fs');
const path = require('path');
const { execSync } = require('child_process');

const root = path.join(__dirname, '..');
const moduleRoot = path.resolve(process.argv[2] || process.env.DRAW_TO_3D || path.join(root, '..', '..', 'Apps', 'draw-to-3d'));
const source = path.join(moduleRoot, 'godot', 'addons', 'draw_to_3d');
const target = path.join(root, 'addons', 'draw_to_3d');
if (!fs.existsSync(source)) {
  console.error(`draw-to-3d addon not found at ${source}`);
  process.exit(1);
}
fs.rmSync(target, { recursive: true, force: true });
fs.mkdirSync(target, { recursive: true });
for (const file of fs.readdirSync(source)) {
  fs.copyFileSync(path.join(source, file), path.join(target, file));
}
let commit = 'unknown';
try {
  commit = execSync('git rev-parse --short HEAD', { cwd: moduleRoot }).toString().trim();
  const dirty = execSync('git status --porcelain -- godot src/engine/profile', { cwd: moduleRoot }).toString().trim();
  if (dirty) commit += '-dirty';
} catch { /* not a git checkout */ }
fs.writeFileSync(path.join(target, 'VERSION'), `draw-to-3d ${commit}\nVendored copy. Do not edit; change Apps/draw-to-3d and re-run tools/sync-draw-to-3d.js.\n`);
console.log(`Vendored draw_to_3d from ${moduleRoot} (${commit}) -> addons/draw_to_3d`);
