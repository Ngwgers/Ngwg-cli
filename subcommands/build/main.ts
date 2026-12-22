// ngwg build — full build through the core engine.
// Fish (main.fish) resolves the core and injects the environment; this file
// only wires the core's public API.

import { applyLogLevel, defaultPlugins, defaultTheme, loadCore, pluginScript, positiveIntegerOption, rootDir, runMain } from "../../lib/bridge.ts";

await runMain(async () => {
  const core = await loadCore();
  const args = applyLogLevel(core, process.argv.slice(2));
  const includeDrafts = args.includes("--include-drafts");
  const concurrency = positiveIntegerOption(args, "--concurrency");
  const log = new core.Logger("ngwg");
  await core.build(rootDir(), {
    log,
    includeDrafts,
    concurrency,
    defaultPlugins: defaultPlugins(),
    defaultTheme: defaultTheme(),
    pluginScript: pluginScript(),
  });
});
