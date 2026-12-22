// ngwg clean resolves only the output-directory setting. It must not load
// Core because this command is also the recovery path for a broken install.
import { lstat, realpath, rm } from "node:fs/promises";
import * as path from "node:path";
import { runMain, rootDir } from "../../lib/bridge.ts";
import { readCliConfig } from "../../lib/config.ts";

function isInside(root: string, target: string): boolean {
  const relative = path.relative(root, target);
  return relative !== "" && relative !== ".." && !relative.startsWith(`..${path.sep}`) && !path.isAbsolute(relative);
}

async function resolveForRemoval(root: string, configured: string): Promise<string> {
  if (!configured.trim()) throw new Error("public_dir must be a non-empty path");
  const lexical = path.resolve(root, configured);
  let cursor = lexical;
  const suffix: string[] = [];
  while (true) {
    try {
      await lstat(cursor);
      break;
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
      const parent = path.dirname(cursor);
      if (parent === cursor) throw error;
      suffix.unshift(path.basename(cursor));
      cursor = parent;
    }
  }
  const actual = path.resolve(await realpath(cursor), ...suffix);
  if (!isInside(root, actual)) {
    throw new Error(`public_dir "${configured}" resolves outside the project root; correct it in ngwg.yaml, then rerun ngwg clean`);
  }
  return lexical;
}

await runMain(async () => {
  const root = await realpath(rootDir());
  let publicDir = "public";
  let cliConfig: ReturnType<typeof readCliConfig>;
  try {
    cliConfig = readCliConfig(root);
  } catch (error) {
    throw new Error(`${(error as Error).message}; fix the YAML, then rerun ngwg clean`);
  }
  if (cliConfig.configFile) {
    if (cliConfig.publicDir !== undefined) {
      if (typeof cliConfig.publicDir !== "string") {
        throw new Error(`public_dir in ${path.basename(cliConfig.configFile)} must be a path string; fix it, then rerun ngwg clean`);
      }
      publicDir = cliConfig.publicDir;
    }
  }

  const output = await resolveForRemoval(root, publicDir);
  await rm(output, { recursive: true, force: true });
  await rm(path.join(root, ".ngwg"), { recursive: true, force: true });
  console.log(`ngwg: removed ${path.relative(root, output) || publicDir} and .ngwg/`);
});
