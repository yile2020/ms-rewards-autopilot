// Microsoft Rewards 每日任务自动点击（ego-browser 运行）
// 用法 (PowerShell):
//   ego-browser nodejs -e "await import('file:///<仓库路径>/ego-script/rewards-auto.mjs')"   （通常直接运行 run.ps1 即可）
// 原理：在已登录的 ego-browser 里打开 rewards.bing.com/earn，
//       把所有带 "+N" 点数、未完成、未锁定的卡片逐个点开（点开即记为完成），再关掉弹出的标签页。

const EARN_URL = "https://rewards.bing.com/earn";
const MAX_CLICKS = 40;
const DWELL_MS = 6000; // 每个任务页停留时间

const log = (...a) => console.log(new Date().toLocaleTimeString(), ...a);
const task = await taskSpace(`bing rewards auto ${Date.now()}`);
const page = task.page("p1");

async function openEarn() {
  await page.goto(EARN_URL, { timeout: 60000 });
  await page.waitForLoadState();
  await page.waitForTimeout(3000);
  // 展开"顯示更多"
  for (let i = 0; i < 3; i++) {
    const has = await page.evaluate(() =>
      [...document.querySelectorAll("button")].some((b) => /顯示更多|显示更多|Show more/i.test(b.innerText)),
    );
    if (!has) break;
    await page.click("loc=role:button[name*='更多']").catch(() => {});
    await page.waitForTimeout(1200);
  }
}

async function readStatus() {
  return page.evaluate(() => {
    const btn = [...document.querySelectorAll("button[aria-label]")].find((b) => /點|点|points/i.test(b.getAttribute("aria-label")));
    return { account: btn?.getAttribute("aria-label") ?? "?" };
  });
}

// 在页面里找下一张可点的卡片，打上标记
async function markNextCard(skip) {
  return page.evaluate((skip) => {
    document.querySelectorAll("[data-auto-target]").forEach((e) => e.removeAttribute("data-auto-target"));
    const cards = [...document.querySelectorAll("main a[href], #moreactivities a[href], section a[href]")];
    for (const a of cards) {
      const text = a.innerText.replace(/\s+/g, " ").trim();
      const href = a.getAttribute("href") || "";
      if (a.getAttribute("data-disabled") === "true") continue;
      if (!/\+\s*\d+/.test(a.innerText) && !/^\+?\d+$/m.test(a.innerText)) continue; // 必须有点数
      if (/已完成|Completed/i.test(text)) continue;
      if (/需要.*會員|需要.*会员|Requires/i.test(text)) continue;
      if (/\/earn\/quest\//.test(href)) continue; // 多步任务单独处理
      if (skip.includes(href + "|" + text)) continue;
      a.setAttribute("data-auto-target", "1");
      a.scrollIntoView({ block: "center" }); // 避免被顶部 header 遮挡
      return { href, text: text.slice(0, 60), key: href + "|" + text };
    }
    return null;
  }, skip);
}

await openEarn();
log("开始", await readStatus());

const tried = [];
const results = [];
for (let i = 0; i < MAX_CLICKS; i++) {
  const card = await markNextCard(tried);
  if (!card) break;
  tried.push(card.key);
  log("点击:", card.text);
  const popupP = page.waitForEvent("popup", { timeout: 8000 }).catch(() => null);
  try {
    await page.click("[data-auto-target='1']", { label: "open reward task" });
  } catch (e) {
    log("  点击失败:", e.message);
    results.push({ ...card, ok: false });
    continue;
  }
  const popup = await popupP;
  await page.waitForTimeout(DWELL_MS);
  if (popup) await popup.close().catch(() => {});
  await openEarn(); // 每次点击后重新加载，否则同一次页面加载里只有第一次点击会被记录
  results.push({ ...card, ok: true });
}

// ---- 抽屉面板里的任务（每日設定連續達標 等卡片点开后右侧弹出的 3 个 +10 任务）----
const drawerTried = [];
async function markNextDrawerTask() {
  // 列出 連續達標 / 晉級活動 区的卡片按钮
  const titles = await page.evaluate(() =>
    [...document.querySelectorAll("[role=group] button")]
      .map((b) => b.innerText.trim().split("\n")[0].trim())
      .filter((t) => t && !/顯示更多|显示更多/.test(t)),
  );
  for (const title of titles) {
    const ok = await page.evaluate((title) => {
      const b = [...document.querySelectorAll("[role=group] button")].find((b) => b.innerText.trim().split("\n")[0].trim() === title);
      if (!b) return false;
      b.setAttribute("data-drawer-btn", "1");
      b.scrollIntoView({ block: "center" });
      return true;
    }, title);
    if (!ok) continue;
    await page.click("[data-drawer-btn='1']", { label: "open streak drawer" }).catch(() => {});
    await page.waitForSelector("[role=dialog]", { timeout: 5000 }).catch(() => {});
    await page.waitForTimeout(1000);
    const found = await page.evaluate((tried) => {
      document.querySelectorAll("[data-drawer-btn]").forEach((e) => e.removeAttribute("data-drawer-btn"));
      const dlg = document.querySelector("[role=dialog]");
      if (!dlg) return null;
      for (const a of dlg.querySelectorAll("a[href]")) {
        const t = a.innerText.replace(/\s+/g, " ").trim();
        const key = a.getAttribute("href");
        if (!/\+\s*\d+/.test(t) || /已完成|Completed/.test(t) || a.getAttribute("data-disabled") === "true") continue;
        if (tried.includes(key)) continue;
        a.setAttribute("data-auto-target", "1");
        a.scrollIntoView({ block: "center" });
        return { key, text: t.slice(0, 50) };
      }
      return null;
    }, drawerTried);
    if (found) return { ...found, drawer: title };
    await page.press("body", "Escape").catch(() => {});
    await page.waitForTimeout(500);
  }
  return null;
}
await openEarn();
for (let i = 0; i < 15; i++) {
  const t = await markNextDrawerTask();
  if (!t) break;
  drawerTried.push(t.key);
  log(`点击 [${t.drawer}]:`, t.text);
  const popupP = page.waitForEvent("popup", { timeout: 8000 }).catch(() => null);
  await page.click("[data-auto-target='1']", { label: "open drawer task" }).catch((e) => log("  失败:", e.message));
  const popup = await popupP;
  await page.waitForTimeout(DWELL_MS);
  if (popup) await popup.close().catch(() => {});
  await openEarn();
}

// ---- 多步任务 (quest / punchcard)：只处理有 "+N" 点数的 ----
await openEarn();
const quests = await page.evaluate(() =>
  [...document.querySelectorAll("a[href*='/earn/quest/']")]
    .filter((a) => /\+\s*\d+/.test(a.innerText) && !/已完成/.test(a.innerText))
    .map((a) => ({ href: a.href.split("?")[0], text: a.innerText.replace(/\s+/g, " ").slice(0, 60) }))
    .filter((q, i, arr) => arr.findIndex((x) => x.href === q.href) === i),
);
for (const q of quests) {
  log("任务:", q.text);
  const clicked = [];
  for (let step = 0; step < 8; step++) {
    await page.goto(q.href, { timeout: 60000 });
    await page.waitForTimeout(3500);
    const next = await page.evaluate((clicked) => {
      document.querySelectorAll("[data-auto-target]").forEach((e) => e.removeAttribute("data-auto-target"));
      const a = [...document.querySelectorAll("main a[href]")].find(
        (a) => a.getAttribute("data-disabled") !== "true" && !clicked.includes(a.getAttribute("href")),
      );
      if (!a) return null;
      a.setAttribute("data-auto-target", "1");
      a.scrollIntoView({ block: "center" });
      return { href: a.getAttribute("href"), text: a.innerText.trim() };
    }, clicked);
    if (!next) break;
    clicked.push(next.href);
    log("  步骤:", next.text);
    const popupP = page.waitForEvent("popup", { timeout: 8000 }).catch(() => null);
    await page.click("[data-auto-target='1']", { label: "open quest step" }).catch((e) => log("  失败:", e.message));
    const popup = await popupP;
    await page.waitForTimeout(DWELL_MS);
    if (popup) await popup.close().catch(() => {});
  }
}

// ---- 儀表板：打开各区块说明（新手任务"探索儀表板"需要），并领取待领取的点数 ----
await page.goto("https://rewards.bing.com/dashboard", { timeout: 60000 });
await page.waitForTimeout(4000);
async function closeDialog() {
  for (let k = 0; k < 3; k++) {
    if (!(await page.evaluate(() => !!document.querySelector("[role=dialog]")))) return;
    await page.click("[role=dialog] >> text=關閉", { label: "close dialog" }).catch(() => page.keyboard.press("Escape"));
    await page.waitForTimeout(800);
  }
}
for (const n of ["您的進度", "每日設定", "您的活動", "精選兌換", "成就", "您的權益"]) {
  await closeDialog();
  await page.click(`button[aria-label="${n}"]`, { label: "open section" }).catch(() => {});
  await page.waitForTimeout(1200);
}
await closeDialog();
const claimable = await page.evaluate(() =>
  [...document.querySelectorAll("button")].find((b) => /準備好領取|准备好领取/.test(b.innerText))?.innerText.match(/\d[\d,]*/)?.[0],
);
if (claimable && claimable !== "0") {
  await page.click("text=準備好領取", { label: "open claim panel" }).catch(() => {});
  await page.waitForTimeout(2000);
  await page.click("loc=role:button[name*='領取點數']", { label: "claim points" })
    .then(() => log("已领取待领点数:", claimable))
    .catch((e) => log("领取失败:", e.message));
  await page.waitForTimeout(3000);
}

// 刷新并统计
await openEarn();
const summary = await page.evaluate(() => {
  const all = [...document.querySelectorAll("a[href], span[data-rac]")].filter((a) => /\+\s*\d+|已完成/.test(a.innerText));
  const done = all.filter((a) => /已完成/.test(a.innerText)).length;
  const pending = all
    .filter((a) => !/已完成|需要.*會員/.test(a.innerText) && /\+\s*\d+/.test(a.innerText))
    .map((a) => a.innerText.replace(/\s+/g, " ").slice(0, 60));
  return { done, pending };
});
log("结束", await readStatus());
log("已点击", results.length, "个；页面显示已完成", summary.done, "个");
if (summary.pending.length) log("仍未完成:", summary.pending);

await task.finish({ keep: [] });
