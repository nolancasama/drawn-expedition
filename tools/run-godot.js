// Runs the Godot console binary with the given args. GODOT env var overrides discovery.
const { spawnSync } = require('child_process');
const fs = require('fs'); const path = require('path'); const os = require('os');
const candidates = [
  process.env.GODOT,
  path.join(os.homedir(), 'Downloads/godot462/Godot_v4.6.2-stable_win64_console.exe'),
  '/Applications/Godot.app/Contents/MacOS/Godot',
  'godot4', 'godot',
].filter(Boolean);
const bin = candidates.find(c => !c.includes('/') && !c.includes('\\') ? true : fs.existsSync(c));
const projectRoot = path.join(__dirname, '..');
const args = process.argv.slice(2);
const env = { ...process.env };
// Keep tooling saves/editor settings inside the checkout, including sandboxed runs.
// Normal desktop launches keep Godot's standard user:// location.
if (process.platform === 'win32') {
  const localData = path.join(projectRoot, '.godot', 'tool-user');
  fs.mkdirSync(localData, { recursive: true });
  const sourceTemplates = path.join(process.env.APPDATA || '', 'Godot', 'export_templates');
  if (args.includes('--export-release') && fs.existsSync(sourceTemplates)) {
    const platform = args[args.indexOf('--export-release') + 1];
    const prefix = platform === 'Web' ? 'web_' : 'windows_';
    for (const version of fs.readdirSync(sourceTemplates)) {
      const source = path.join(sourceTemplates, version);
      if (!fs.statSync(source).isDirectory()) continue;
      const destination = path.join(localData, 'Godot', 'export_templates', version);
      fs.mkdirSync(destination, { recursive: true });
      for (const file of fs.readdirSync(source)) {
        if (!file.startsWith(prefix) && file !== 'version.txt') continue;
        const target = path.join(destination, file);
        if (!fs.existsSync(target)) fs.copyFileSync(path.join(source, file), target);
      }
    }
  }
  env.APPDATA = localData;
}
const r = spawnSync(bin, args, { stdio: 'inherit', cwd: projectRoot, env });
if (r.error) console.error(r.error.message);
process.exit(r.status ?? 1);
