// 用 ego-browser 在真实页面上测试 extension/tasks.js 里的注入函数（不需要安装扩展）
// 用法 (PowerShell):
//   ego-browser nodejs -e "await import('file:///D:/CODE/ms-rewards-autopilot/test/page-functions.mjs')"
// 注意：会真的点击未完成的任务。
const fs = await import("node:fs/promises");
const tmp = "D:/CODE/ms-rewards-autopilot/test/.tmp/";
await fs.mkdir(tmp, { recursive: true });
await fs.copyFile("D:/CODE/ms-rewards-autopilot/extension/tasks.js", tmp + "tasks.mjs"); // ego 的 Node 按 .mjs 识别 ESM
const T = await import("file:///" + tmp + "tasks.mjs?" + Date.now());
await fs.rm(tmp, { recursive: true, force: true });

const task = await taskSpace(`rewards ext test ${Date.now()}`);
const page = task.page("p1");
const go = async (url) => { await page.goto(url, { timeout: 60000 }); await page.waitForTimeout(3500); };
try {
  await go("https://rewards.bing.com/earn");
  console.log("readPoints:", await page.evaluate(T.readPoints));
  console.log("readTodayPoints:", await page.evaluate(T.readTodayPoints));
  console.log("readStreaks:", await page.evaluate(T.readStreaks));
  console.log("expandMore:", await page.evaluate(T.expandMore));
  console.log("clickNextCard:", await page.evaluate(T.clickNextCard, []));
  await go("https://rewards.bing.com/earn");
  const n = await page.evaluate(T.countDrawers);
  console.log("countDrawers:", n);
  for (let d = 0; d < n; d++) console.log(`clickDrawerTask(${d}):`, await page.evaluate(T.clickDrawerTask, { index: d, tried: [] }));
  await go("https://rewards.bing.com/earn");
  const quests = await page.evaluate(T.listQuests);
  console.log("listQuests:", quests);
  if (quests[0]) { await go(quests[0].url); console.log("clickNextQuestStep:", await page.evaluate(T.clickNextQuestStep, [])); }
  await go("https://rewards.bing.com/dashboard");
  console.log("dashboardChores:", await page.evaluate(T.dashboardChores));
  await go("https://rewards.bing.com/earn");
  await page.evaluate(T.expandMore);
  console.log("pendingSummary:", await page.evaluate(T.pendingSummary));
} finally {
  await task.finish({ keep: [] });
}
