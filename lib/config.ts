// CLI-side project configuration reader.
//
// This module is intentionally independent of Ngwg-core: the CLI needs these
// values before it can locate and import Core. Bun.YAML is the one YAML parser
// used by the CLI, while Core exposes its own parseYaml wrapper over the same
// runtime parser.

import * as path from "node:path";
import { existsSync, readFileSync } from "node:fs";

export type ProjectConfig = Record<string, any>;

export function selectConfigPath(rootDir: string): string | undefined {
  return ["ngwg.yaml", "ngwg.yml"]
    .map((name) => path.join(rootDir, name))
    .find((file) => existsSync(file));
}

export function parseProjectConfig(text: string, label = "ngwg.yaml"): ProjectConfig {
  let config: unknown;
  try {
    config = Bun.YAML.parse(text);
  } catch (error) {
    throw new Error(`cannot parse ${label}: ${(error as Error).message}`);
  }
  if (config === null || typeof config !== "object" || Array.isArray(config)) {
    throw new Error(`${label} must contain a YAML mapping`);
  }
  return config as ProjectConfig;
}

export function readProjectConfig(rootDir: string): ProjectConfig | undefined {
  const file = selectConfigPath(rootDir);
  if (!file) return undefined;
  return parseProjectConfig(readFileSync(file, "utf8"), path.basename(file));
}

export function declaredCoreUrl(config: ProjectConfig | undefined): string | undefined {
  const value = config?.Ngwg?.["core-repo-url"];
  return typeof value === "string" && value.trim() ? value.trim() : undefined;
}

export function declaredThemeUrl(config: ProjectConfig | undefined, name: string): string | undefined {
  const declaration = config?.themes?.[name];
  const value = typeof declaration === "string" ? declaration : declaration?.url;
  return typeof value === "string" && value.trim() ? value.trim() : undefined;
}

/** Resolve the small set of config values needed before Core is available. */
export function readCliConfig(rootDir: string): {
  configFile?: string;
  config?: ProjectConfig;
  coreUrl?: string;
  theme?: string;
  plugins: Record<string, unknown>;
  publicDir?: unknown;
} {
  const configFile = selectConfigPath(rootDir);
  const config = configFile ? parseProjectConfig(readFileSync(configFile, "utf8"), path.basename(configFile)) : undefined;
  const themeValue = config?.theme;
  const theme = typeof themeValue === "string"
    ? themeValue
    : themeValue && typeof themeValue === "object" && !Array.isArray(themeValue)
      ? Object.keys(themeValue)[0]
      : undefined;
  return {
    configFile,
    config,
    coreUrl: declaredCoreUrl(config),
    theme,
    plugins: config?.plugins && typeof config.plugins === "object" && !Array.isArray(config.plugins)
      ? config.plugins
      : {},
    publicDir: config?.public_dir,
  };
}

// Fish calls this file before resolving Core. Keep its output to one scalar
// line so YAML quoting, comments, folded block scalars and spaces are already
// interpreted by Bun rather than reimplemented in Fish.
if (import.meta.main) {
  const [command, rootDir, name] = process.argv.slice(2);
  if (!command || !rootDir) {
    console.error("usage: bun lib/config.ts <core-url|theme-url> <project-root> [theme-name]");
    process.exit(2);
  }
  try {
    const { config, coreUrl } = readCliConfig(rootDir);
    const value = command === "core-url"
      ? coreUrl
      : command === "theme-url" && name
        ? declaredThemeUrl(config, name)
        : command === "theme-name"
          ? readCliConfig(rootDir).theme
          : undefined;
    if (command !== "core-url" && command !== "theme-url" && command !== "theme-name") {
      throw new Error(`unknown config query "${command}"`);
    }
    if (value) process.stdout.write(`${value}\n`);
  } catch (error) {
    console.error(`ngwg: ${(error as Error).message}`);
    process.exit(1);
  }
}
