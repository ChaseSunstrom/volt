// The Volt extension: starts the language server (`voltc lsp`) for .volt files, and offers bolt's
// commands as tasks (with a problem matcher for voltc's errors) in folders that hold a bolt.toml.
// The server's code lenses call two commands from here: volt.showLocations (references, attached
// fns, the types that attach a trait) and volt.run (Run above main).
// voltc and bolt are found where a terminal would find them (see find.ts), and the status bar
// says whether the server is running. In a workspace that isn't trusted nothing runs: there's the
// highlighting and the snippets.
import { execFile } from "child_process";
import * as fs from "fs";
import * as path from "path";
import * as vscode from "vscode";
import { LanguageClient, LanguageClientOptions, ServerOptions, State } from "vscode-languageclient/node";
import { find, forgetShell, targetArgs, toolEnv, where } from "./find";

const GUIDE = "https://chasesunstrom.github.io/volt/editors/vscode/";
let client: LanguageClient | undefined;
let status: vscode.StatusBarItem;
/** the last start or stop asked for: they run one after the other */
let turn: Promise<void> = Promise.resolve();

function settings(): vscode.WorkspaceConfiguration {
  return vscode.workspace.getConfiguration("volt");
}

function folders(): string[] {
  return (vscode.workspace.workspaceFolders ?? []).map((f) => f.uri.fsPath);
}

/** voltc or bolt: the setting's path, or where a terminal would find it */
function locate(name: "voltc" | "bolt"): { path: string; how: string } | undefined {
  const setting = settings().get<string>(name === "voltc" ? "serverPath" : "boltPath") || name;
  return find(name, where(setting, folders()));
}

/** the environment voltc and bolt run in: each finds the other, and voltc its C compiler */
function env(): NodeJS.ProcessEnv {
  const tools = [locate("voltc")?.path, locate("bolt")?.path].filter((p) => p !== undefined);
  return toolEnv(where("", folders()), tools);
}

/** the same for a task, which adds to VS Code's environment: only what differs */
function taskEnv(): { [key: string]: string } {
  const all = Object.entries(env()).filter(([k, v]) => v !== undefined && v !== process.env[k]);
  return Object.fromEntries(all) as { [key: string]: string };
}

function show(state: "running" | "missing" | "failed", detail: string): void {
  status.text = state === "running" ? "$(zap) Volt" : "$(warning) Volt";
  status.tooltip = `${detail}\nClick to restart the language server.`;
  status.show();
}

async function notFound(what: string, setting: string): Promise<void> {
  const pick = await vscode.window.showErrorMessage(what, "Set path", "Install guide");
  if (pick === "Set path") {
    await vscode.commands.executeCommand("workbench.action.openSettings", setting);
  } else if (pick === "Install guide") {
    await vscode.env.openExternal(vscode.Uri.parse(GUIDE));
  }
}

async function startServer(): Promise<void> {
  if (!vscode.workspace.isTrusted) {
    return;
  }
  const voltc = locate("voltc");
  if (!voltc) {
    const setting = settings().get<string>("serverPath");
    const what = setting && setting !== "voltc" ? `volt.serverPath is ${setting}, which isn't a voltc that can run.` : "can't find voltc: not on PATH, in your shell's PATH, ~/.local/bin or a Volt checkout.";
    show("missing", `Volt: ${what}`);
    void notFound(`Volt: ${what} Errors, completion and hover need it.`, "volt.serverPath");
    return;
  }
  const std = settings().get<string>("stdPath");
  // stdin and stdout (no transport given: one would add --stdio to the arguments)
  const server: ServerOptions = { command: voltc.path, args: std ? ["lsp", "--std", std] : ["lsp"], options: { env: env() } };
  const options: LanguageClientOptions = {
    documentSelector: [{ scheme: "file", language: "volt" }],
    outputChannelName: "Volt Language Server",
    initializationOptions: {
      inlayHints: {
        types: settings().get<boolean>("inlayHints.types", true),
        parameters: settings().get<boolean>("inlayHints.parameters", true),
        closingBraces: settings().get<boolean>("inlayHints.closingBraces", true),
      },
    },
  };
  const c = new LanguageClient("volt", "Volt", server, options);
  client = c;
  // (the client starts a server that ended again, a few times)
  c.onDidChangeState((e) => {
    if (client === c && e.newState === State.Running) {
      show("running", `Volt language server: ${voltc.path} (found through ${voltc.how})`);
    } else if (client === c && e.newState === State.Stopped) {
      show("failed", "Volt: the language server ended (see Output, Volt Language Server).");
    }
  });
  try {
    await c.start();
  } catch (e) {
    client = undefined;
    show("failed", `Volt: \`${voltc.path} lsp\` didn't start: ${e}`);
    void notFound(`Volt: \`${voltc.path} lsp\` didn't start (${e}). It may need std: set volt.stdPath or $VOLT_STD.`, "volt.stdPath");
  }
}

async function stopServer(): Promise<void> {
  const c = client;
  client = undefined;
  await c?.stop().catch(() => {}); // (one that never got going has nothing to stop)
}

function restart(): Promise<void> {
  forgetShell();
  turn = turn.then(stopServer).then(startServer);
  return turn;
}

// bolt's everyday commands, for each workspace folder that is a bolt package or workspace
class BoltTasks implements vscode.TaskProvider {
  static readonly COMMANDS: [string, string[], vscode.TaskGroup | undefined][] = [
    ["check", [], undefined],
    ["build", [], vscode.TaskGroup.Build],
    ["build", ["--release"], vscode.TaskGroup.Build],
    ["run", [], undefined],
    ["test", [], vscode.TaskGroup.Test],
    ["clean", [], vscode.TaskGroup.Clean],
  ];

  provideTasks(): vscode.Task[] {
    const tasks: vscode.Task[] = [];
    for (const folder of vscode.workspace.workspaceFolders ?? []) {
      if (!fs.existsSync(path.join(folder.uri.fsPath, "bolt.toml"))) {
        continue;
      }
      for (const [command, args, group] of BoltTasks.COMMANDS) {
        const task = this.task(folder, { type: "bolt", command, args });
        task.group = group;
        tasks.push(task);
      }
    }
    return tasks;
  }

  resolveTask(task: vscode.Task): vscode.Task | undefined {
    const def = task.definition as vscode.TaskDefinition & { command?: string; args?: string[] };
    if (!def.command || typeof task.scope !== "object") {
      return undefined;
    }
    return this.task(task.scope, { type: "bolt", command: def.command, args: def.args ?? [] });
  }

  private task(folder: vscode.WorkspaceFolder, def: { type: string; command: string; args: string[] }): vscode.Task {
    const bolt = locate("bolt")?.path ?? (settings().get<string>("boltPath") || "bolt");
    const name = [def.command, ...def.args].join(" ");
    const exec = new vscode.ProcessExecution(bolt, [def.command, ...def.args], { cwd: folder.uri.fsPath, env: taskEnv() });
    return new vscode.Task(def, folder, name, "bolt", exec, ["$volt"]);
  }
}

// the folder holding the bolt.toml above file, if any
function packageDir(file: string): string | undefined {
  for (let dir = path.dirname(file); ; dir = path.dirname(dir)) {
    if (fs.existsSync(path.join(dir, "bolt.toml"))) {
      return dir;
    }
    if (path.dirname(dir) === dir) {
      return undefined;
    }
  }
}

/** bolt's arguments to run the program file is part of; undefined when no target of its package has it */
function boltRun(bolt: string, pkg: string, file: string): Promise<string[] | undefined> {
  return new Promise((done) => {
    const args = ["metadata", "--quiet", "--offline"];
    execFile(bolt, args, { cwd: pkg, env: env(), timeout: 20000, maxBuffer: 1 << 26 }, (error, out) => {
      try {
        // (without an answer: the package's own program, and bolt says what's wrong)
        done(error ? ["run"] : targetArgs(JSON.parse(out), fs.realpathSync(file)));
      } catch {
        done(["run"]);
      }
    });
  });
}

/** Run above main: `bolt run` of its target in a bolt package, else `voltc run FILE` */
async function run(uri: vscode.Uri): Promise<void> {
  if (uri.scheme !== "file") {
    void vscode.window.showErrorMessage("Volt: save the file to run it.");
    return;
  }
  const file = uri.fsPath;
  const pkg = packageDir(file);
  const bolt = locate("bolt")?.path;
  const args = pkg && bolt ? await boltRun(bolt, pkg, file) : undefined;
  const tool = args ? bolt : locate("voltc")?.path;
  if (!tool) {
    void notFound("Volt: can't find voltc to run the program with.", "volt.serverPath");
    return;
  }
  const exec = new vscode.ProcessExecution(tool, args ?? ["run", file], { cwd: args ? pkg : path.dirname(file), env: taskEnv() });
  const scope = vscode.workspace.getWorkspaceFolder(uri) ?? vscode.TaskScope.Workspace;
  const task = new vscode.Task({ type: "bolt", command: "run" }, scope, `run ${path.basename(file)}`, "volt", exec, ["$volt"]);
  await vscode.tasks.executeTask(task);
}

type Pos = { line: number; character: number };
/** a code lens's locations, shown the way references are (the server sends them as LSP JSON) */
function showLocations(uri: string, at: Pos, locs: { uri: string; range: { start: Pos; end: Pos } }[]): Thenable<unknown> {
  const pos = (p: Pos) => new vscode.Position(p.line, p.character);
  const list = locs.map((l) => new vscode.Location(vscode.Uri.parse(l.uri), new vscode.Range(pos(l.range.start), pos(l.range.end))));
  return vscode.commands.executeCommand("editor.action.showReferences", vscode.Uri.parse(uri), pos(at), list);
}

type Expansion = { range: { start: Pos; end: Pos }; text: string };
/** Volt: Expand Comptime: what the comptime code on the cursor's line (or, with nothing there, in the
 * whole file) became, in a document beside it */
async function expand(): Promise<void> {
  const editor = vscode.window.activeTextEditor;
  if (!client || !editor) {
    return;
  }
  const uri = editor.document.uri.toString();
  const ask = (line?: number) => client!.sendRequest<Expansion[]>("volt/expand", { textDocument: { uri }, line });
  let list = await ask(editor.selection.active.line);
  if (list.length === 0) {
    list = await ask();
  }
  list.sort((a, b) => a.range.start.line - b.range.start.line || a.range.start.character - b.range.start.character);
  const name = vscode.workspace.asRelativePath(editor.document.uri);
  const body = list.length === 0
    ? `// ${name}: no comptime code here\n`
    : list.map((e) => `// ${name}:${e.range.start.line + 1}:${e.range.start.character + 1}\n${e.text}\n`).join("\n");
  const doc = await vscode.workspace.openTextDocument({ language: "volt", content: body });
  await vscode.window.showTextDocument(doc, { viewColumn: vscode.ViewColumn.Beside, preview: true });
}

export async function activate(context: vscode.ExtensionContext): Promise<void> {
  status = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Left, 0);
  status.command = "volt.restartServer";
  context.subscriptions.push(
    status,
    vscode.tasks.registerTaskProvider("bolt", new BoltTasks()),
    vscode.commands.registerCommand("volt.restartServer", restart),
    vscode.commands.registerCommand("volt.showLocations", showLocations),
    vscode.commands.registerCommand("volt.run", async (uri?: string) => {
      const u = uri ? vscode.Uri.parse(uri) : vscode.window.activeTextEditor?.document.uri;
      if (u) {
        await run(u);
      }
    }),
    vscode.commands.registerCommand("volt.expand", expand),
    vscode.workspace.onDidChangeConfiguration(async (e) => {
      if (["serverPath", "stdPath", "boltPath", "inlayHints"].some((k) => e.affectsConfiguration(`volt.${k}`))) {
        await restart();
      }
    }),
    vscode.workspace.onDidGrantWorkspaceTrust(restart),
  );
  await restart();
}

export function deactivate(): Thenable<void> | undefined {
  return client?.stop();
}
