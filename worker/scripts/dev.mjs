import { spawn } from "node:child_process";

const npm = process.platform === "win32" ? "npm.cmd" : "npm";
const worker = spawn(process.execPath, ["server.mjs"], {
  stdio: "inherit",
  env: { ...process.env, PORT: "8080" }
});
const vite = spawn(npm, ["exec", "vite", "--", "--config", "vite.config.mjs"], {
  stdio: "inherit",
  env: process.env
});

let stopping = false;
function stop(code = 0) {
  if (stopping) return;
  stopping = true;
  worker.kill("SIGTERM");
  vite.kill("SIGTERM");
  setTimeout(() => process.exit(code), 250).unref();
}

worker.on("exit", (code) => stop(code || 0));
vite.on("exit", (code) => stop(code || 0));
for (const signal of ["SIGINT", "SIGTERM"]) {
  process.on(signal, () => stop(0));
}
