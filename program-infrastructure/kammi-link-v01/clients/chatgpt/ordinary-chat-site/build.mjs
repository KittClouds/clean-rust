import { copyFile, mkdir, readFile } from "node:fs/promises";

const root = new URL("./", import.meta.url);
const manifest = new URL(".openai/hosting.json", root);
const config = JSON.parse(await readFile(manifest, "utf8"));
if (!config.capabilities?.includes("mcp")) {
  throw new Error("The hosting manifest must declare MCP.");
}
for (const directory of ["dist/server/", "dist/.openai/"]) {
  await mkdir(new URL(directory, root), { recursive: true });
}
await copyFile(new URL("worker/index.js", root), new URL("dist/server/index.js", root));
await copyFile(manifest, new URL("dist/.openai/hosting.json", root));
