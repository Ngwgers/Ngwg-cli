// ngwg add — create a new post (subcommands/add/main.fish hands over here).
//
// Two modes:
//   interactive (default)  a minimal TUI: title, publish date (pre-filled
//                          with today, editable), tags, categories; ↑↓ to
//                          move between fields, Enter to confirm
//   flags (any of -L/-T/-C/-D)  create without a UI:
//                          ngwg add -L "Title" -T tag1 tag2 -C Category -D 2026-05-05
//                          (-D defaults to today; -L is required here)
//
// The post lands in <source_dir>/_posts/<date>-<slug>.md.

import { applyLogLevel, loadCore, rootDir, runMain } from "../../lib/bridge.ts";
import * as path from "node:path";
import { existsSync } from "node:fs";
import { writeFile } from "node:fs/promises";

type Log = { ok(msg: string): void; info(msg: string): void };

export interface AddArgs {
  label?: string;
  tags: string[];
  categories: string[];
  date?: string;
  help: boolean;
  /** true when the caller passed any content flag → non-interactive mode */
  flagsMode: boolean;
}

/** Parse `ngwg add` arguments. -T/-C collect values until the next flag. */
export function parseAddArgs(argv: string[]): AddArgs {
  const out: AddArgs = { tags: [], categories: [], help: false, flagsMode: false };
  const requiredValue = (index: number, flag: string): string => {
    const value = argv[index + 1];
    if (value === undefined || value.startsWith("-")) {
      throw new Error(`flag '${flag}' requires a value (see ${ADD_USAGE.split("\n")[0]})`);
    }
    return value;
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const collect = (): string[] => {
      const vals: string[] = [];
      while (i + 1 < argv.length && !argv[i + 1].startsWith("-")) {
        vals.push(argv[++i]);
      }
      if (vals.length === 0) {
        throw new Error(`flag '${a}' requires at least one value (see ${ADD_USAGE.split("\n")[0]})`);
      }
      return vals;
    };
    switch (a) {
      case "-L":
      case "--label":
      case "--title":
        out.label = requiredValue(i++, a);
        break;
      case "-T":
      case "--tags":
        out.tags.push(...collect());
        break;
      case "-C":
      case "--categories":
      case "--category":
        out.categories.push(...collect());
        break;
      case "-D":
      case "--date":
        out.date = requiredValue(i++, a);
        break;
      case "-h":
      case "--help":
        out.help = true;
        break;
      default:
        if (a.startsWith("-")) {
          throw new Error(`unknown flag '${a}' (supported: -L -T -C -D -h)`);
        }
        throw new Error(
          `unexpected argument '${a}' — use flags (-L -T -C -D) or run \`ngwg add\` without args for the interactive form`,
        );
    }
  }
  out.flagsMode = out.label !== undefined || out.tags.length > 0 || out.categories.length > 0 || out.date !== undefined;
  return out;
}

export const ADD_USAGE = `usage: ngwg add [-L title] [-T tag...] [-C category...] [-D date]

  ngwg add                          interactive form (TUI)
  ngwg add -L "Hello World"          flags mode; -D defaults to today
  ngwg add -L Title -T tag1 tag2 -C Category -D 2026-05-05

  -L, --label <title>      post title
  -T, --tags <tag...>      tags (space separated)
  -C, --categories <c...>  categories (space separated)
  -D, --date <YYYY-MM-DD>  publish date (default: today)`;

export function today(): string {
  const d = new Date();
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

/** Quote a scalar for the frontmatter so `:` `#` `"` never break the YAML. */
function yamlScalar(v: string): string {
  return `"${v.replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;
}

function yamlList(name: string, values: string[]): string {
  if (values.length === 0) return "";
  return `${name}:\n${values.map((v) => `  - ${yamlScalar(v)}`).join("\n")}\n`;
}

/** The post file content (exported for tests). */
export function buildPostContent(args: { label: string; date: string; tags: string[]; categories: string[] }): string {
  let fm = `---\ntitle: ${yamlScalar(args.label)}\ndate: ${yamlScalar(args.date)}\n`;
  fm += yamlList("tags", args.tags);
  fm += yamlList("categories", args.categories);
  fm += `---\n\n# ${args.label}\n\nStart writing here.\n`;
  return fm;
}

/** Resolve where the new post goes (exported for tests). */
export async function resolveTarget(
  core: any,
  rootDir: string,
  args: { label: string; date: string; tags: string[]; categories: string[] },
): Promise<{ file: string; content: string }> {
  const config = await core.loadUserConfig(rootDir).catch((e: Error) => {
    throw new (core.ConfigError as new (m: string) => Error)(`${e.message}\nRun \`ngwg init\` to create a site configuration first.`);
  });
  const postsDir = path.resolve(rootDir, config.source_dir ?? "source", "_posts");
  const file = path.join(postsDir, `${args.date}-${core.slugify(args.label)}.md`);
  return { file, content: buildPostContent(args) };
}

function validDate(v: string): boolean {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(v);
  if (!match) return false;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  if (month < 1 || month > 12 || day < 1) return false;
  const leap = year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0);
  const daysInMonth = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1];
  return day <= daysInMonth;
}

export async function addCommand(core: any, argv: string[], root: string, log: Log): Promise<void> {
  const args = parseAddArgs(argv);
  if (args.help) {
    console.log(ADD_USAGE);
    return;
  }

  let parsed: { label: string; date: string; tags: string[]; categories: string[] };

  if (!args.flagsMode) {
    if (!process.stdin.isTTY) {
      throw new Error("stdin is not a terminal, so the interactive prompt cannot start. Use flags instead:\n" + ADD_USAGE);
    }
    const form = await runTui(core, root);
    if (!form) {
      log.info("Cancelled; no files were created.");
      return;
    }
    parsed = form;
  } else {
    if (!args.label || !args.label.trim()) {
      throw new Error("Flag mode requires a title: ngwg add -L \"Title\" (or run ngwg add for the interactive prompt)\n" + ADD_USAGE);
    }
    const date = args.date ?? today();
    if (!validDate(date)) {
      throw new Error(`Date must use YYYY-MM-DD format; received: ${args.date}`);
    }
    parsed = { label: args.label.trim(), date, tags: args.tags, categories: args.categories };
  }

  const { file, content } = await resolveTarget(core, root, parsed);
  if (existsSync(file)) {
    throw new Error(`File already exists: ${file}`);
  }
  await writeFile(file, content);
  log.ok(`Created ${file}`);
}

// --- minimal TUI -------------------------------------------------------------
// Zero-dependency form on a raw-mode stdin: printable keys edit the active
// field, Backspace deletes, ↑/↓ move between fields, Enter advances/confirms,
// `e` on the confirmation screen resumes editing with the entered values.

interface Field {
  label: string;
  value: string;
  placeholder: string;
}

interface FormResult {
  label: string;
  date: string;
  tags: string[];
  categories: string[];
}

function splitList(v: string): string[] {
  return v
    .split(/[,，]/)
    .map((s) => s.trim())
    .filter(Boolean);
}

async function readKey(): Promise<string> {
  return new Promise((resolve) => {
    const cb = (data: Buffer) => {
      process.stdin.removeListener("data", cb);
      resolve(data.toString());
    };
    process.stdin.on("data", cb);
  });
}

const CLEAR = "\x1b[2J\x1b[H";
const CYAN = "\x1b[36m";
const DIM = "\x1b[2m";
const YELLOW = "\x1b[33m";
const RESET = "\x1b[0m";

function newFields(): Field[] {
  return [
    { label: "Title", value: "", placeholder: "Post title (required)" },
    { label: "Date", value: today(), placeholder: "YYYY-MM-DD" },
    { label: "Tags", value: "", placeholder: "Comma-separated; optional" },
    { label: "Categories", value: "", placeholder: "Comma-separated; optional" },
  ];
}

async function runTui(core: any, root: string): Promise<FormResult | null> {
  return runTuiSession(core, root, newFields());
}

/** The form and confirmation loop (fresh start and editing share it). */
async function runTuiSession(core: any, root: string, fields: Field[]): Promise<FormResult | null> {
  let active = 0;
  let message = "";

  process.stdin.setRawMode(true);
  try {
    while (true) {
      let out = `${CLEAR}\n  ngwg add — New Post\n\n`;
      fields.forEach((f, i) => {
        const cur = i === active;
        const text = f.value || (cur ? "" : `${DIM}${f.placeholder}${RESET}`);
        out += `  ${cur ? `${CYAN}▸${RESET}` : " "} ${f.label}  ${cur ? `${CYAN}${f.value}${RESET}` : text}${cur ? "█" : ""}\n`;
      });
      out += `\n  ${DIM}Enter: next field / ↑↓: change field / Ctrl+C: cancel${RESET}\n`;
      if (message) out += `  ${YELLOW}${message}${RESET}\n`;
      process.stdout.write(out);
      message = "";

      const key = await readKey();
      if (key === "\x03") return null; // Ctrl+C
      if (key === "\x7f" || key === "\b") {
        fields[active].value = fields[active].value.slice(0, -1);
        continue;
      }
      if (key === "\x1b[A") {
        active = (active + fields.length - 1) % fields.length;
        continue;
      }
      if (key === "\x1b[B") {
        active = (active + 1) % fields.length;
        continue;
      }
      if (key === "\r" || key === "\n") {
        if (active < fields.length - 1) {
          active++;
          continue;
        }
        if (!fields[0].value.trim()) {
          message = "Title cannot be empty.";
          active = 0;
          continue;
        }
        if (!validDate(fields[1].value.trim())) {
          message = `Date must use YYYY-MM-DD format; received: ${fields[1].value.trim() || "(empty)"}`;
          active = 1;
          continue;
        }
        break; // move to confirmation
      }
      const printable = key.replace(/[\x00-\x1f\x7f]/g, "");
      if (printable) fields[active].value += printable;
    }

    const parsed: FormResult = {
      label: fields[0].value.trim(),
      date: fields[1].value.trim(),
      tags: splitList(fields[2].value),
      categories: splitList(fields[3].value),
    };

    // ---- confirmation loop ----
    while (true) {
      const target = await resolveTarget(core, root, parsed).catch((e: Error) => ({
        file: `(configuration error: ${e.message.split("\n")[0]})`,
        content: "",
      }));
      process.stdout.write(
        `${CLEAR}\n  Ready to create:\n\n    ${target.file}\n\n` +
          DIM +
          target.content
            .split("\n")
            .map((l) => `    ${l}`)
            .join("\n") +
          RESET +
          `\n\n  ${CYAN}Y${RESET} Create · ${CYAN}e${RESET} Edit · ${CYAN}q${RESET} Cancel\n`,
      );
      const key = (await readKey()).toLowerCase();
      if (key === "y" || key === "\r" || key === "\n") return parsed;
      if (key === "e" || key === "\x1b[A" || key === "\x1b[B") {
        active = 0;
        return await runTuiSession(core, root, fields); // resume editing, values kept
      }
      if (key === "q" || key === "\x03") return null;
    }
  } finally {
    process.stdin.setRawMode(false);
  }
}

// entry: fish resolves the core and hands over; raw-mode stdin keeps the
// event loop alive after TUI completion, so exit explicitly
if (import.meta.main) {
  await runMain(async () => {
    const core = await loadCore();
    const log = new core.Logger("ngwg");
    const rest = applyLogLevel(core, process.argv.slice(2));
    await addCommand(core, rest, rootDir(), log);
    process.exit(0);
  });
}
