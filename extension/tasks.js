// 注入到 rewards.bing.com 页面里执行的函数。
// 每个函数都必须自包含（chrome.scripting.executeScript 只序列化函数体，不能引用外部变量）。
// 同一套函数也被 test/ 下的 ego-browser 测试脚本通过 page.evaluate 调用。

/** 读取账号总点数 */
export function readPoints() {
  for (const el of document.querySelectorAll("[aria-label]")) {
    const m = el.getAttribute("aria-label").match(/([\d,]+)\s*(點|点|points)/i);
    if (m) return Number(m[1].replace(/,/g, ""));
  }
  return null;
}

/** 读取"今天的點數" */
export function readTodayPoints() {
  const label = [...document.querySelectorAll("p")].find((p) => /^((?:今天的|今日)(?:點數|积分|点数|積分)|Today['’]s points)$/i.test(p.textContent.trim()));
  const box = label?.closest("button") || label?.closest("a") || label?.parentElement?.parentElement;
  const m = box?.innerText.replace(label.textContent, "").match(/\d[\d,]*/);
  return m ? Number(m[0].replace(/,/g, "")) : null;
}

/** 读取各連續達標卡片的进度，例如 { title: "每日設定連續達標", progress: "活動: 3/3" } */
export function readStreaks() {
  return [...document.querySelectorAll("[role=group] button")]
    .map((b) => {
      const lines = b.innerText.split("\n").map((s) => s.trim()).filter(Boolean);
      const progress = lines.find((l) => /[:：]\s*\d+\s*\/\s*\d+/.test(l));
      return progress ? { title: lines[0], progress } : null;
    })
    .filter(Boolean);
}

/** 展开"顯示更多" */
export async function expandMore() {
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  for (let i = 0; i < 3; i++) {
    const b = [...document.querySelectorAll("button")].find((b) => /^(顯示更多|显示更多|Show more)$/i.test(b.innerText.trim()));
    if (!b) return i;
    b.click();
    await sleep(1200);
  }
  return 3;
}

/** 点击下一张未完成、未锁定、带 +N 点数的卡片（不含多步任务卡）。返回点击的卡片或 null */
export function clickNextCard(tried) {
  const DONE = /已完成|Completed/i;
  const LOCK = /需要.*(會員|会员)|Requires .*level|Level \d required/i;
  for (const a of document.querySelectorAll("a[href]")) {
    if (a.closest("[role=dialog]")) continue;
    const href = a.getAttribute("href") || "";
    const text = a.innerText.replace(/\s+/g, " ").trim();
    if (!/\+\s*\d+/.test(text) || DONE.test(text) || LOCK.test(text)) continue;
    if (a.getAttribute("data-disabled") === "true") continue;
    if (/\/earn\/quest\//.test(href)) continue;
    const key = href + "|" + text.slice(0, 40);
    if (tried.includes(key)) continue;
    a.scrollIntoView({ block: "center" });
    a.click();
    return { key, text: text.slice(0, 60) };
  }
  return null;
}

/** "連續達標/晉級活動"区有抽屉面板的卡片数量 */
export function countDrawers() {
  return [...document.querySelectorAll("[role=group] button")].filter((b) => !/顯示更多|显示更多|Show more/i.test(b.innerText)).length;
}

/** 打开第 index 个卡片的抽屉面板，点击其中第一个未完成的 +N 任务（如每日設定的 3 个任务） */
export async function clickDrawerTask({ index, tried }) {
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const closeDialog = async () => {
    for (let k = 0; k < 3; k++) {
      const dlg = document.querySelector("[role=dialog]");
      if (!dlg) return;
      const close = [...dlg.querySelectorAll("button")].find((b) => /關閉|关闭|Close/i.test(b.getAttribute("aria-label") || b.innerText));
      if (close) close.click();
      else document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
      await sleep(600);
    }
  };
  const b = [...document.querySelectorAll("[role=group] button")].filter((b) => !/顯示更多|显示更多|Show more/i.test(b.innerText))[index];
  if (!b) return null;
  const title = b.innerText.trim().split("\n")[0].trim();
  await closeDialog();
  b.scrollIntoView({ block: "center" });
  b.click();
  await sleep(1500);
  const dlg = document.querySelector("[role=dialog]");
  if (dlg) {
    for (const a of dlg.querySelectorAll("a[href]")) {
      const text = a.innerText.replace(/\s+/g, " ").trim();
      const key = a.getAttribute("href");
      if (!/\+\s*\d+/.test(text) || /已完成|Completed/i.test(text) || a.getAttribute("data-disabled") === "true") continue;
      if (tried.includes(key)) continue;
      a.click();
      return { key, text: text.slice(0, 60), drawer: title };
    }
  }
  await closeDialog();
  return null;
}

/** 列出带 +N 点数且未完成的多步任务 (quest) 链接 */
export function listQuests() {
  const seen = new Set();
  return [...document.querySelectorAll("a[href*='/earn/quest/']")]
    .filter((a) => /\+\s*\d+/.test(a.innerText) && !/已完成|Completed/i.test(a.innerText))
    .map((a) => ({ url: a.href.split("?")[0], text: a.innerText.replace(/\s+/g, " ").slice(0, 60) }))
    .filter((q) => (seen.has(q.url) ? false : seen.add(q.url)));
}

/** 在 quest 页面里点击下一个可用（未锁定）的步骤 */
export function clickNextQuestStep(clicked) {
  const root = document.querySelector("main") || document.body;
  const a = [...root.querySelectorAll("a[href]")].find(
    (a) => a.getAttribute("data-disabled") !== "true" && !clicked.includes(a.getAttribute("href")),
  );
  if (!a) return null;
  a.scrollIntoView({ block: "center" });
  a.click();
  return { key: a.getAttribute("href"), text: a.innerText.trim().slice(0, 40) };
}

/** 儀表板：逐个打开各区块（"探索儀表板"新手任务需要），然后领取待领取点数 */
export async function dashboardChores() {
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const closeDialog = async () => {
    for (let k = 0; k < 3; k++) {
      const dlg = document.querySelector("[role=dialog]");
      if (!dlg) return;
      const close = [...dlg.querySelectorAll("button")].find((b) => /關閉|关闭|Close/i.test(b.getAttribute("aria-label") || b.innerText));
      if (close) close.click();
      else document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
      await sleep(600);
    }
  };
  const names = ["您的進度", "每日設定", "您的活動", "精選兌換", "成就", "您的權益",
    "您的进度", "每日设置", "您的活动", "精选兑换", "您的权益", "Your progress", "Daily set", "Your activity", "Achievements"];
  let opened = 0;
  for (const n of names) {
    const b = document.querySelector(`button[aria-label="${n}"]`);
    if (!b) continue;
    await closeDialog();
    b.click();
    opened++;
    await sleep(1200);
  }
  await closeDialog();
  let claimed = null;
  const claimCard = [...document.querySelectorAll("button")].find((b) => /準備好領取|准备好领取|Ready to claim/i.test(b.innerText));
  const amount = claimCard?.innerText.match(/\d[\d,]*/)?.[0];
  if (claimCard && amount && amount !== "0") {
    claimCard.click();
    await sleep(2000);
    const btn = [...document.querySelectorAll("[role=dialog] button")].find((b) => /領取點數|领取积分|领取点数|Claim points/i.test(b.innerText));
    if (btn) {
      btn.click();
      claimed = amount;
      await sleep(3000);
    }
    await closeDialog();
  }
  return { opened, claimed };
}

/** 汇总：仍未完成的 +N 卡片/任务 */
export function pendingSummary() {
  return [...document.querySelectorAll("a[href]")]
    .map((a) => a.innerText.replace(/\s+/g, " ").trim())
    .filter((t) => /\+\s*\d+/.test(t) && !/已完成|Completed|需要.*(會員|会员)/i.test(t))
    .map((t) => t.slice(0, 50));
}
