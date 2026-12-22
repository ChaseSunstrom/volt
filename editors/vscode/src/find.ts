// Finding voltc and bolt without relying on VS Code's PATH: an editor started from a desktop menu
// doesn't read ~/.bashrc, so the PATH line the install guide adds there isn't in it. No vscode
// import here, so tests can run this with plain node.
import { execFileSync } from "child_process";
import * as fs from "fs";
import * as os from "os";
import * as path from "path";

export interface Where {
  /** the setting's value: a path, or a bare name (the default) */
  setting: string;
  /** the workspace folders' paths */
  folders: string[];
  env: NodeJS.ProcessEnv;
  home: string;
  /** the login shell's PATH (asked once, lazily); undefined when it can't be asked */
  shellPath?: () => string | undefined;
  /** the system's, unless a test says another */
  platform?: NodeJS.Platform;
}

const isWindows = (w: Where) => (w.platform ?? process.platform) === "win32";

/** the program at p: p itself, or on Windows p.exe (what isn't an .exe there needs a shell to run) */
function program(p: string, w: Where): string | undefined {
  try {
    if (isWindows(w)) {
      const exe = p.toLowerCase().endsWith(".exe") ? p : p + ".exe";
      return fs.statSync(exe).isFile() ? exe : undefined;
    }
    const st = fs.statSync(p);
    return st.isFile() && (st.mode & 0o111) !== 0 ? p : undefined;
  } catch {
    return undefined;
  }
}

/** the name PATH has in env (Windows spells it Path, and a copy of process.env minds the case) */
function pathKey(env: NodeJS.ProcessEnv): string {
  return "PATH" in env ? "PATH" : (Object.keys(env).find((k) => k.toUpperCase() === "PATH") ?? "PATH");
}

function dirs(pathVar: string | undefined, w: Where): string[] {
  return (pathVar ?? "").split(isWindows(w) ? ";" : ":").filter((d) => d.length > 0);
}

function onPath(name: string, pathVar: string | undefined, w: Where): string | undefined {
  for (const dir of dirs(pathVar, w)) {
    const p = program(path.join(dir, name), w);
    if (p) {
      return p;
    }
  }
  return undefined;
}

/** the PATH an interactive login shell sets up (what a terminal sees) */
export function loginShellPath(env: NodeJS.ProcessEnv): string | undefined {
  if (process.platform === "win32") {
    return undefined;
  }
  try {
    // printenv, not echo $PATH: fish's $PATH is a list. The profile can print anything around it
    const shell = env.SHELL || "/bin/sh";
    const ask = "echo; echo __VOLT_PATH__; printenv PATH";
    const out = execFileSync(shell, ["-ilc", ask], { env, timeout: 4000, encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] });
    const lines = out.split("\n");
    const at = lines.lastIndexOf("__VOLT_PATH__");
    return at < 0 ? undefined : lines[at + 1]?.trim();
  } catch {
    return undefined;
  }
}

/**
 * where `name` (voltc or bolt) is, and how it was found: the setting when it's a path (or another
 * name, on PATH); else PATH, the login shell's PATH, ~/.local/bin, and a Volt checkout in a workspace
 * folder or ~/volt (voltc in voltc/target/{release,debug}, bolt in target/{release,debug})
 */
export function find(name: string, w: Where): { path: string; how: string } | undefined {
  const setting = w.setting.trim().replace(/^~(?=$|[\\/])/, () => w.home);
  if (/[\\/]/.test(setting)) {
    const p = program(setting, w);
    return p ? { path: p, how: "the setting" } : undefined;
  }
  const wanted = setting || name;
  const direct = onPath(wanted, w.env[pathKey(w.env)], w);
  if (direct) {
    return { path: direct, how: "PATH" };
  }
  const viaShell = onPath(wanted, w.shellPath?.(), w);
  if (viaShell) {
    return { path: viaShell, how: "your shell's PATH" };
  }
  if (wanted !== name) {
    return undefined;
  }
  const local = program(path.join(w.home, ".local", "bin", name), w);
  if (local) {
    return { path: local, how: "~/.local/bin" };
  }
  const sub = name === "voltc" ? ["voltc", "target"] : ["target"];
  for (const root of [...w.folders, path.join(w.home, "volt")]) {
    for (const profile of ["release", "debug"]) {
      // (voltc: also of a workspace opened at voltc/ itself)
      const p = program(path.join(root, ...sub, profile, name), w) ?? (name === "voltc" ? program(path.join(root, "target", profile, name), w) : undefined);
      if (p) {
        return { path: p, how: "a Volt checkout" };
      }
    }
  }
  return undefined;
}

/**
 * the environment to run the tools found in: w's, with each one's directory on PATH (voltc's server
 * asks bolt for a package's libraries), and then the login shell's (a C compiler can be only there)
 */
export function toolEnv(w: Where, tools: string[]): NodeJS.ProcessEnv {
  const key = pathKey(w.env);
  const have = dirs(w.env[key], w);
  const missing = tools.map((t) => path.dirname(t)).filter((d) => !have.includes(d));
  if (missing.length === 0) {
    return { ...w.env };
  }
  const all = [...new Set([...have, ...missing, ...dirs(w.shellPath?.(), w)])];
  return { ...w.env, [key]: all.join(isWindows(w) ? ";" : ":") };
}

/** what `bolt metadata` answers, as far as it's read here */
export interface Metadata {
  packages?: { name: string; manifest_path: string; targets?: { kind: string; name: string; src_path: string }[] }[];
}

/**
 * bolt's arguments to run the program file is part of: the executable or example whose source it is,
 * or whose directory it's in (the nearest). undefined when it's in none
 */
export function targetArgs(meta: Metadata, file: string): string[] | undefined {
  let best: { pkg: string; kind: string; name: string; src: string } | undefined;
  for (const p of meta.packages ?? []) {
    for (const t of p.targets ?? []) {
      const rel = path.relative(t.src_path, file);
      const inside = rel === "" || (!rel.startsWith("..") && !path.isAbsolute(rel));
      if ((t.kind === "bin" || t.kind === "example") && inside && (!best || t.src_path.length > best.src.length)) {
        best = { pkg: p.name, kind: t.kind, name: t.name, src: t.src_path };
      }
    }
  }
  return best && ["run", "-p", best.pkg, `--${best.kind}`, best.name];
}

/** what the login shell said, once asked: starting one can take a second */
let shell: { path: string | undefined } | undefined;

/** ask the login shell again next time (its profile may have changed) */
export function forgetShell(): void {
  shell = undefined;
}

/** find with the real environment */
export function where(setting: string, folders: string[]): Where {
  return {
    setting,
    folders,
    env: process.env,
    home: os.homedir(),
    shellPath: () => (shell ??= { path: loginShellPath(process.env) }).path,
  };
}
