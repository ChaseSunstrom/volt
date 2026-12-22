// The voltc/bolt finder (src/find.ts): where it looks, in order. Run with `npm test` (after `npm run build`).
const assert = require("node:assert");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { test } = require("node:test");
const { find, loginShellPath, targetArgs, toolEnv } = require("../out/find.js");

function tree() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "volt-find-"));
  const exe = (...parts) => {
    // (Windows runs what ends in .exe)
    const p = path.join(root, ...parts) + (process.platform === "win32" && !/\.\w+$/.test(parts.at(-1)) ? ".exe" : "");
    fs.mkdirSync(path.dirname(p), { recursive: true });
    fs.writeFileSync(p, "#!/bin/sh\n");
    fs.chmodSync(p, 0o755);
    return p;
  };
  return { root, exe };
}

const none = (home) => ({ setting: "voltc", folders: [], env: { PATH: "" }, home, shellPath: () => undefined });

test("a path in the setting wins, and a wrong one finds nothing", () => {
  const { root, exe } = tree();
  const mine = exe("custom", "voltc");
  exe("bin", "voltc");
  const w = { ...none(root), setting: mine, env: { PATH: path.join(root, "bin") } };
  assert.deepStrictEqual(find("voltc", w), { path: mine, how: "the setting" });
  assert.strictEqual(find("voltc", { ...w, setting: path.join(root, "nope") }), undefined);
});

test("PATH, then the login shell's PATH", () => {
  const { root, exe } = tree();
  const onPath = exe("bin", "voltc");
  const inShell = exe("shellbin", "voltc");
  assert.deepStrictEqual(find("voltc", { ...none(root), env: { PATH: path.join(root, "bin") } }), { path: onPath, how: "PATH" });
  assert.deepStrictEqual(find("voltc", { ...none(root), shellPath: () => path.join(root, "shellbin") }), { path: inShell, how: "your shell's PATH" });
});

test("~/.local/bin, then a Volt checkout in a folder or ~/volt", () => {
  const { root, exe } = tree();
  const local = exe(".local", "bin", "voltc");
  assert.deepStrictEqual(find("voltc", none(root)), { path: local, how: "~/.local/bin" });
  fs.rmSync(local);
  const checkout = path.join(root, "work", "volt");
  const voltc = exe("work", "volt", "voltc", "target", "release", "voltc");
  const bolt = exe("work", "volt", "target", "release", "bolt");
  assert.deepStrictEqual(find("voltc", { ...none(root), folders: [checkout] }), { path: voltc, how: "a Volt checkout" });
  assert.strictEqual(find("bolt", { ...none(root), setting: "bolt", folders: [checkout] }).path, bolt);
  const home = exe("volt", "voltc", "target", "debug", "voltc");
  assert.strictEqual(find("voltc", none(root)).path, home);
});

test("on Windows: .exe is found without being written, and only an .exe can be run", () => {
  const { root, exe } = tree();
  const win = { ...none(root), platform: "win32" };
  const local = exe(".local", "bin", "voltc.exe");
  assert.strictEqual(find("voltc", win).path, local);
  // a shell script of that name (Git Bash's PATH has some) isn't a program there
  exe("bin", "voltc");
  exe("bin", "voltc.cmd");
  assert.strictEqual(find("voltc", { ...win, env: { PATH: path.join(root, "bin") } }).path, local);
  const checkout = exe("work", "voltc", "target", "release", "voltc.exe");
  fs.rmSync(local);
  assert.strictEqual(find("voltc", { ...win, folders: [path.join(root, "work")] }).path, checkout);
  // the setting, with its .exe or not, and ~\\ for the home directory
  assert.strictEqual(find("voltc", { ...win, setting: checkout }).path, checkout);
  assert.strictEqual(find("voltc", { ...win, setting: checkout.slice(0, -4) }).path, checkout);
  const home = exe("tools", "voltc.exe");
  assert.strictEqual(find("voltc", { ...win, setting: "~/tools/voltc" }).path, home);
  assert.ok(find("voltc", { ...win, home: path.join(root, "tools"), setting: "~\\voltc.exe" }) || path.sep === "/");
  // Windows spells it Path; a copy of process.env no longer finds it as PATH
  const dir = path.dirname(checkout);
  assert.strictEqual(find("voltc", { ...win, env: { Path: `${path.join(root, "none")};${dir}` } }).path, checkout);
});

test("a setting that is another name is looked for on PATH", () => {
  const { root, exe } = tree();
  const other = exe("bin", "voltc-23");
  assert.deepStrictEqual(find("voltc", { ...none(root), setting: "voltc-23", env: { PATH: path.join(root, "bin") } }), { path: other, how: "PATH" });
  assert.strictEqual(find("voltc", { ...none(root), setting: "voltc-24", env: { PATH: path.join(root, "bin") } }), undefined);
});

test("the login shell's PATH, whatever its profile prints", { skip: process.platform === "win32" }, () => {
  const { root } = tree();
  const shell = path.join(root, "sh");
  fs.writeFileSync(shell, '#!/bin/sh\nprintf "welcome back"\nPATH=/one:/two:$PATH\nshift\neval "$1"\necho bye\n');
  fs.chmodSync(shell, 0o755);
  assert.strictEqual(loginShellPath({ SHELL: shell, PATH: "/bin:/usr/bin" }), "/one:/two:/bin:/usr/bin");
  assert.strictEqual(loginShellPath({ SHELL: path.join(root, "nope"), PATH: "/bin" }), undefined);
});

test("the tools run with their own directories, and the shell's PATH, on PATH", { skip: process.platform === "win32" }, () => {
  const { root, exe } = tree();
  const voltc = exe("a", "voltc");
  const bolt = exe("b", "bolt");
  const w = { ...none(root), env: { PATH: "/usr/bin", HOME: "/h" }, shellPath: () => `/usr/bin:/opt/cc/bin:${path.dirname(bolt)}` };
  const env = toolEnv(w, [voltc, bolt]);
  assert.strictEqual(env.PATH, `/usr/bin:${path.dirname(voltc)}:${path.dirname(bolt)}:/opt/cc/bin`);
  assert.strictEqual(env.HOME, "/h");
  // found on PATH: it's as it was, and no shell is asked
  const asked = { ...w, env: { PATH: `${path.dirname(voltc)}:${path.dirname(bolt)}` }, shellPath: () => assert.fail("asked the shell") };
  assert.strictEqual(toolEnv(asked, [voltc, bolt]).PATH, asked.env.PATH);
  // one PATH, under the name it has
  const win = toolEnv({ ...none(root), platform: "win32", env: { Path: "C:\\Windows" } }, [voltc]);
  assert.deepStrictEqual(win, { Path: `C:\\Windows;${path.dirname(voltc)}` });
});

test("Run picks the bolt target the file is part of", () => {
  const pkg = path.join(path.sep, "w", "demo");
  const at = (...p) => path.join(pkg, ...p);
  const meta = {
    packages: [
      { name: "dep", manifest_path: path.join(path.sep, "w", "dep", "bolt.toml"), targets: [{ kind: "bin", name: "dep", src_path: path.join(path.sep, "w", "dep", "src") }] },
      {
        name: "demo",
        manifest_path: at("bolt.toml"),
        targets: [
          { kind: "lib", name: "demo", src_path: at("lib") },
          { kind: "bin", name: "demo", src_path: at("src") },
          { kind: "bin", name: "tool", src_path: at("src", "tool") },
          { kind: "example", name: "hello", src_path: at("examples", "hello.volt") },
        ],
      },
    ],
  };
  assert.deepStrictEqual(targetArgs(meta, at("src", "main.volt")), ["run", "-p", "demo", "--bin", "demo"]);
  assert.deepStrictEqual(targetArgs(meta, at("src", "tool", "main.volt")), ["run", "-p", "demo", "--bin", "tool"]);
  assert.deepStrictEqual(targetArgs(meta, at("examples", "hello.volt")), ["run", "-p", "demo", "--example", "hello"]);
  // a file of no target is a program of its own
  assert.strictEqual(targetArgs(meta, at("scratch.volt")), undefined);
  assert.strictEqual(targetArgs(meta, at("srcs", "x.volt")), undefined);
  assert.strictEqual(targetArgs({}, at("src", "main.volt")), undefined);
});

test("nothing anywhere", () => {
  const { root } = tree();
  assert.strictEqual(find("voltc", none(root)), undefined);
});
