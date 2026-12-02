// 用桩对象加载 extension/background.js，检查语法和导入（不执行真实流程）
// 用法：ego-browser nodejs -e "await import('file:///D:/CODE/ms-rewards-autopilot/test/load-background.mjs')"
const fs = await import("node:fs/promises");
const dir = "D:/CODE/ms-rewards-autopilot/extension/";
const tmp = "D:/CODE/ms-rewards-autopilot/test/.tmp/";
await fs.mkdir(tmp, { recursive: true });
await fs.copyFile(dir + "tasks.js", tmp + "tasks.mjs");
await fs.writeFile(tmp + "background.mjs", (await fs.readFile(dir + "background.js", "utf8")).replace("./tasks.js", "./tasks.mjs"));
const calls = [];
const stub = (path) => new Proxy(function () {}, {
  get: (_t, k) => (k === "then" ? undefined : stub(path + "." + String(k))),
  apply: (_t, _this, args) => { calls.push(path); return Promise.resolve({}); },
});
globalThis.chrome = stub("chrome");
const mod = await import("file:///" + tmp + "background.mjs?" + Date.now());
console.log("loaded OK, exports:", Object.keys(mod));
console.log("listeners registered:", [...new Set(calls)]);
await fs.rm(tmp, { recursive: true, force: true });
