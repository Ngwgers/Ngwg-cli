import { existsSync, readFileSync, writeFileSync } from "node:fs";
import * as path from "node:path";
import { spawnSync } from "node:child_process";
import { parseProjectConfig, readProjectConfig } from "./config.ts";
import { defaultPluginDeclarations } from "./default-plugins.ts";

type Kind = "plugins" | "themes";
type Entry = { url: string; commit: string; version: string };
type Lock = { lockVersion: 1; coreVersion?: string; plugins: Record<string, Entry>; themes: Record<string, Entry> };

const LOCK_VERSION = 1 as const;

export function isRemoteComponentUrl(url: string): boolean {
  return !/^(?:\/|\.\/|\.\.\/|file:\/\/)/.test(url.trim());
}

function isRemoteThemeUrl(url: string): boolean {
  // Core uses bare paths directly, while file:// theme declarations are
  // cloned into the project store and therefore have a lockable Git commit.
  return !/^(?:\/|\.\/|\.\.\/)/.test(url.trim());
}

export function readLock(rootDir: string): Lock {
  const file = path.join(rootDir, "ngwg.lock");
  if (!existsSync(file)) return { lockVersion: LOCK_VERSION, plugins: {}, themes: {} };
  let raw: any;
  try {
    raw = parseProjectConfig(readFileSync(file, "utf8"), "ngwg.lock");
  } catch (error) {
    throw new Error(`cannot read ngwg.lock: ${(error as Error).message}; fix the file or regenerate it with ngwg lock`);
  }
  if (!raw || typeof raw !== "object" || Array.isArray(raw) || raw.lockVersion !== LOCK_VERSION) {
    throw new Error("ngwg.lock must be a mapping with lockVersion: 1; regenerate it with ngwg lock");
  }
  const normalized: Lock = {
    lockVersion: LOCK_VERSION,
    coreVersion: typeof raw.coreVersion === "string" ? raw.coreVersion : undefined,
    plugins: Object.create(null),
    themes: Object.create(null),
  };
  for (const kind of ["plugins", "themes"] as const) {
    const entries = raw[kind] ?? {};
    if (!entries || typeof entries !== "object" || Array.isArray(entries)) {
      throw new Error(`ngwg.lock ${kind} must be a mapping`);
    }
    for (const [name, entry] of Object.entries(entries)) {
      const value = entry as any;
      if (
        !value || typeof value !== "object" || Array.isArray(value) ||
        typeof value.url !== "string" || !value.url.trim() ||
        typeof value.commit !== "string" || !/^(?:[a-f\d]{40}|[a-f\d]{64})$/i.test(value.commit) ||
        typeof value.version !== "string" || !value.version.trim()
      ) {
        throw new Error(`ngwg.lock ${kind}.${name} needs url, a full Git commit, and version; regenerate it with ngwg lock`);
      }
      normalized[kind][name] = { url: value.url, commit: value.commit.toLowerCase(), version: value.version };
    }
  }
  return normalized;
}

function writeLock(rootDir: string, lock: Lock): void {
  writeFileSync(path.join(rootDir, "ngwg.lock"), `${JSON.stringify(lock, null, 2)}\n`, "utf8");
}

function gitHead(dir: string): string {
  const res = spawnSync("git", ["-C", dir, "rev-parse", "HEAD"], { encoding: "utf8" });
  if (res.status !== 0) throw new Error(`cannot read Git commit in ${dir}: ${res.stderr || "not a Git checkout"}`);
  const commit = res.stdout.trim().toLowerCase();
  if (!/^(?:[a-f\d]{40}|[a-f\d]{64})$/.test(commit)) throw new Error(`invalid Git commit in ${dir}`);
  return commit;
}

function readManifestVersion(dir: string, kind: Kind): string | undefined {
  const file = path.join(dir, kind === "plugins" ? "ngwg-plugin.yaml" : "theme.yaml");
  if (!existsSync(file)) throw new Error(`missing ${path.basename(file)} in ${dir}; install the component first, then rerun ngwg lock`);
  const manifest = parseProjectConfig(readFileSync(file, "utf8"), path.basename(file));
  return typeof manifest.version === "string" && manifest.version.trim() ? manifest.version : undefined;
}

function manifestVersion(dir: string, kind: Kind): string {
  const version = readManifestVersion(dir, kind);
  if (!version) throw new Error(`${kind === "plugins" ? "ngwg-plugin.yaml" : "theme.yaml"} in ${dir} needs a version`);
  return version;
}

function pluginStore(rootDir: string): string {
  return process.env.NGWG_PLUGIN_DIR || path.join(rootDir, ".ngwg", "plugins");
}

function themeRoot(rootDir: string, name: string, config: Record<string, any>): string | undefined {
  const candidates: string[] = [];
  const declaration = config.themes?.[name];
  const url = typeof declaration === "string" ? declaration : declaration?.url;
  if (typeof url === "string" && /^(?:\/|\.\/|\.\.\/)/.test(url.trim())) {
    candidates.push(path.resolve(rootDir, url.trim()));
  }
  if (name.includes("/") || name.startsWith(".")) {
    candidates.push(path.resolve(rootDir, name));
  } else {
    if (process.env.NGWG_THEMES) candidates.push(path.join(process.env.NGWG_THEMES, name));
    candidates.push(path.join(rootDir, ".ngwg", "themes", name));
    if (process.env.HOME) candidates.push(path.join(process.env.HOME, ".ngwg", "themes", name));
    // The CLI injects a fallback directory for the built-in pacific theme.
    if (name === "pacific" && process.env.NGWG_DEFAULT_THEME) candidates.push(process.env.NGWG_DEFAULT_THEME);
  }
  return candidates.find((candidate) => existsSync(path.join(candidate, "theme.yaml")));
}

function activeThemeName(config: Record<string, any>): string | undefined {
  const theme = config.theme;
  if (typeof theme === "string") return theme;
  if (theme && typeof theme === "object" && !Array.isArray(theme)) return Object.keys(theme)[0];
  return undefined;
}

function pluginSources(rootDir: string, config: Record<string, any>): Record<string, string> {
  const themeName = activeThemeName(config);
  const root = themeName ? themeRoot(rootDir, themeName, config) : undefined;
  const themeManifest = root && existsSync(path.join(root, "theme.yaml"))
    ? parseProjectConfig(readFileSync(path.join(root, "theme.yaml"), "utf8"), "theme.yaml")
    : {};
  const defaults = defaultPluginDeclarations();
  const configured = config.plugins ?? {};
  if (!configured || typeof configured !== "object" || Array.isArray(configured)) {
    throw new Error('ngwg.yaml "plugins" must be a mapping before running ngwg lock');
  }
  const result: Record<string, string> = Object.create(null);
  for (const [key, declaration] of Object.entries(configured)) {
    if (
      declaration !== null && typeof declaration !== "string" &&
      (typeof declaration !== "object" || Array.isArray(declaration))
    ) {
      throw new Error(`plugins.${key} must be a URL/path string or a { url, option } map`);
    }
    const url = typeof declaration === "string" ? declaration : (declaration as any)?.url;
    if (url !== undefined && typeof url !== "string") {
      throw new Error(`plugins.${key}.url must be a URL/path string`);
    }
    if (typeof url === "string" && url.trim()) {
      result[key] = url.trim();
    } else {
      const themeSource = themeManifest?.plugins?.optional?.[key] ?? defaults[key] ?? themeManifest?.plugins?.required?.[key];
      if (typeof themeSource === "string" && themeSource.trim()) {
        result[key] = themeSource.trim();
        continue;
      }
      if (defaults[key]) continue;
      throw new Error(`plugin "${key}" has no source URL; declare plugins.${key}: <url-or-path> in ngwg.yaml, then rerun ngwg lock`);
    }
  }
  for (const [key, url] of Object.entries(themeManifest?.plugins?.required ?? {})) {
    if (!Object.hasOwn(configured, key) && typeof url === "string" && url.trim()) result[key] = url.trim();
  }
  for (const [key, url] of Object.entries(defaults)) {
    if (!result[key]) result[key] = url;
  }
  return result;
}

function sourceForTheme(config: Record<string, any>, name: string): string | undefined {
  const declaration = config.themes?.[name];
  const value = typeof declaration === "string" ? declaration : declaration?.url;
  return typeof value === "string" && value.trim() ? value.trim() : undefined;
}

export function captureProjectLock(rootDir: string): Lock {
  const config = readProjectConfig(rootDir) ?? {};
  const lock: Lock = { lockVersion: LOCK_VERSION, coreVersion: "0.3.0", plugins: {}, themes: {} };
  const themeName = activeThemeName(config);
  if (themeName) {
    const root = themeRoot(rootDir, themeName, config);
    const url = sourceForTheme(config, themeName);
    const resolvedUrl = url ?? (
      !themeName.includes("/") && !themeName.startsWith(".") && root
        ? remoteOrigin(root)
        : undefined
    );
    if (resolvedUrl && isRemoteThemeUrl(resolvedUrl)) {
      if (!root) throw new Error(`theme "${themeName}" is not installed; run ngwg build or ngwg update theme ${themeName}, then rerun ngwg lock`);
      lock.themes[themeName] = { url: resolvedUrl, commit: gitHead(root), version: manifestVersion(root, "themes") };
    }
  }
  for (const [key, url] of Object.entries(pluginSources(rootDir, config))) {
    if (!isRemoteComponentUrl(url)) continue;
    if (key.includes("/") || key === "." || key === "..") throw new Error(`invalid plugin key "${key}" in component declarations`);
    const root = path.join(pluginStore(rootDir), key);
    if (!existsSync(path.join(root, "ngwg-plugin.yaml"))) {
      throw new Error(`plugin "${key}" is not installed; run ngwg plugin install-all, then rerun ngwg lock`);
    }
    lock.plugins[key] = { url, commit: gitHead(root), version: manifestVersion(root, "plugins") };
  }
  return lock;
}

function remoteOrigin(dir: string): string | undefined {
  const res = spawnSync("git", ["-C", dir, "remote", "get-url", "origin"], { encoding: "utf8" });
  return res.status === 0 && res.stdout.trim() ? res.stdout.trim() : undefined;
}

export function refreshLockEntry(rootDir: string, kind: Kind, name: string, sourceOverride?: string): void {
  const lock = readLock(rootDir);
  const config = readProjectConfig(rootDir) ?? {};
  const sources = kind === "plugins" ? pluginSources(rootDir, config) : {};
  const store = kind === "plugins" ? path.join(pluginStore(rootDir), name) : path.join(rootDir, ".ngwg", "themes", name);
  const url = sourceOverride || (kind === "plugins" ? sources[name] : sourceForTheme(config, name)) || remoteOrigin(store);
  const remote = url && (kind === "plugins" ? isRemoteComponentUrl(url) : isRemoteThemeUrl(url));
  if (!url || !remote) {
    delete lock[kind][name];
  } else if (existsSync(path.join(store, kind === "plugins" ? "ngwg-plugin.yaml" : "theme.yaml"))) {
    const version = readManifestVersion(store, kind);
    if (!version) {
      if (lock[kind][name]) {
        throw new Error(`${kind === "plugins" ? "ngwg-plugin.yaml" : "theme.yaml"} in ${store} needs a version to refresh ngwg.lock`);
      }
      return;
    }
    lock[kind][name] = { url, commit: gitHead(store), version };
  }
  lock.coreVersion ??= "0.3.0";
  writeLock(rootDir, lock);
}

export function refreshAllLockEntries(rootDir: string, kind: Kind): void {
  const config = readProjectConfig(rootDir) ?? {};
  const names = kind === "plugins"
    ? Object.keys(pluginSources(rootDir, config))
    : Object.keys(config.themes ?? {});
  const lock = readLock(rootDir);
  for (const name of names) {
    const before = kind === "plugins" ? lock.plugins[name] : lock.themes[name];
    try {
      refreshLockEntry(rootDir, kind, name);
    } catch (error) {
      if (before) throw error;
    }
  }
}

async function main(): Promise<void> {
  const [command, rootDir, kind, name, url] = process.argv.slice(2);
  if (!command || !rootDir) throw new Error("usage: bun lib/component-lock.ts <lock|refresh|refresh-all|get> <project-root> [plugins|themes] [name]");
  if (command === "lock") {
    writeLock(rootDir, captureProjectLock(rootDir));
    console.log("ngwg: wrote ngwg.lock");
    return;
  }
  if (command === "refresh" && (kind === "plugins" || kind === "themes") && name) {
    refreshLockEntry(rootDir, kind, name, url);
    return;
  }
  if (command === "refresh-all" && (kind === "plugins" || kind === "themes")) {
    refreshAllLockEntries(rootDir, kind);
    return;
  }
  if (command === "get" && (kind === "plugins" || kind === "themes") && name) {
    const entry = readLock(rootDir)[kind][name];
    if (entry) console.log(`${entry.url}\t${entry.commit}\t${entry.version}`);
    return;
  }
  throw new Error("invalid lock command");
}

if (import.meta.main) {
  main().catch((error) => {
    console.error(`ngwg: ${(error as Error).message}`);
    process.exit(1);
  });
}
