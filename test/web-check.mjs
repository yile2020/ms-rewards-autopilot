// 离线模拟 ego-browser，不访问 Rewards。运行 node test/web-check.mjs
import assert from "node:assert/strict";

let calls = 0;
async function check(label, options = {}) {
  const urls = [], output = [];
  let closed = 0;
  globalThis.location = { hostname: options.host ?? "rewards.bing.com" };
  globalThis.document = {
    querySelector: () => null,
    querySelectorAll: (sel) => sel === "p" && label
      ? [{ textContent: label, closest: () => ({ innerText: label + "\n1,234" }) }] : [],
  };
  const page = {
    async goto(url) {
      urls.push(url);
      if (options.offline) throw new Error("net::ERR_INTERNET_DISCONNECTED");
    },
    async waitForFunction(fn) { fn(); },
    async evaluate(fn, arg) { return fn(arg); },
    async waitForTimeout() {},
  };
  globalThis.createTaskSpace = async () => ({
    page: () => page,
    async finish({ keep }) { assert.deepEqual(keep, []); closed++; },
  });
  const log = console.log;
  console.log = (...args) => output.push(args.join(" "));
  try {
    const query = options.run ? "" : "check&";
    await import(`../ego-script/rewards-auto.mjs?${query}test=${++calls}`);
  } finally {
    console.log = log;
    assert.equal(closed, 1);
    if (!options.run) assert.deepEqual(urls, ["https://rewards.bing.com/earn"]);
  }
  assert.ok(output.some((line) => line.includes("今天的点数: 1,234")));
  if (options.run) assert.ok(output.some((line) => line.includes("本次点击: 卡片 0 个")));
}

for (const label of ["今日积分", "今天的點數", "今天的积分", "Today's points"]) await check(label);
await check("今日积分", { run: true });
await assert.rejects(check(null), /没有读到 Rewards 进度/);
await assert.rejects(check(null, { host: "login.live.com" }), /未登录 Rewards/);
await assert.rejects(check(null, { run: true, offline: true }), /ERR_INTERNET_DISCONNECTED/);
console.log("网页自检、空任务、登录跳转和断网清理测试通过");
