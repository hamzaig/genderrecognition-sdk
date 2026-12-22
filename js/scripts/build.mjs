// Builds dist/esm (import) and dist/cjs (require) from src with the local TypeScript.
import { execFileSync } from "node:child_process";
import { rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";

const root = new URL("..", import.meta.url);
const tsc = createRequire(import.meta.url).resolve("typescript/bin/tsc");
const run = (project) => execFileSync(process.execPath, [tsc, "-p", project], { cwd: root, stdio: "inherit" });

rmSync(new URL("dist", root), { recursive: true, force: true });
run("tsconfig.json");
run("tsconfig.cjs.json");
writeFileSync(new URL("dist/cjs/package.json", root), `${JSON.stringify({ type: "commonjs" })}\n`);
console.log("built dist/esm and dist/cjs");
