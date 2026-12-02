import {
  readPoints, expandMore, clickNextCard, countDrawers, clickDrawerTask,
  listQuests, clickNextQuestStep, dashboardChores, pendingSummary,
} from "./tasks.js";

const EARN = "https://rewards.bing.com/earn";
const DASHBOARD = "https://rewards.bing.com/dashboard";
const DWELL_MS = 6000;
const DEFAULTS = { auto: true, startHour: 8, minimized: false };

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const today = () => new Date().toLocaleDateString("sv"); // YYYY-MM-DD 本地日期

async function settings() {
  const { settings } = await chrome.storage.local.get("settings");
  return { ...DEFAULTS, ...settings };
}

async function log(...parts) {
  const line = `${new Date().toLocaleTimeString()} ${parts.join(" ")}`;
  console.log(line);
  const { logs = [] } = await chrome.storage.local.get("logs");
  logs.push(line);
  await chrome.storage.local.set({ logs: logs.slice(-300) });
}

// ---------- 标签页工具 ----------
function waitComplete(tabId, timeout = 45000) {
  return new Promise((resolve) => {
    const done = () => { chrome.tabs.onUpdated.removeListener(onUpd); clearTimeout(t); resolve(); };
    const onUpd = (id, info) => { if (id === tabId && info.status === "complete") done(); };
    const t = setTimeout(done, timeout);
    chrome.tabs.onUpdated.addListener(onUpd);
    chrome.tabs.get(tabId).then((tab) => { if (tab.status === "complete" && tab.url?.startsWith("https://rewards.bing.com")) done(); }).catch(done);
  });
}
async function go(tabId, url) {
  await chrome.tabs.update(tabId, { url });
  await sleep(500);
  await waitComplete(tabId);
  await sleep(3000); // 等 React 渲染
}
async function exec(tabId, func, ...args) {
  const [res] = await chrome.scripting.executeScript({ target: { tabId }, func, args });
  return res?.result;
}
async function closeOtherTabs(windowId, keepTabId) {
  const tabs = await chrome.tabs.query({ windowId });
  const extra = tabs.filter((t) => t.id !== keepTabId).map((t) => t.id);
  if (extra.length) await chrome.tabs.remove(extra).catch(() => {});
}

// ---------- 主流程 ----------
let running = false;

export async function runAll(reason = "manual") {
  if (running) return { skipped: "already running" };
  running = true;
  const keepAlive = setInterval(() => chrome.runtime.getPlatformInfo(), 20000);
  const cfg = await settings();
  let win;
  const result = { date: today(), reason, clicked: [], start: null, end: null, pending: [], error: null };
  await chrome.storage.local.set({ status: "running" });
  chrome.action.setBadgeText({ text: "…" });
  try {
    await log(`== 开始运行 (${reason}) ==`);
    win = await chrome.windows.create({
      url: EARN, focused: false,
      ...(cfg.minimized ? { state: "minimized" } : { width: 1280, height: 900 }),
    });
    const tabId = win.tabs[0].id;
    await waitComplete(tabId);
    await sleep(3000);
    const login = await exec(tabId, () => location.hostname);
    if (login !== "rewards.bing.com") throw new Error("未登录 Rewards（被跳转到 " + login + "），请先在 Edge 里登录 rewards.bing.com");
    result.start = await exec(tabId, readPoints);
    await log("当前点数:", result.start);

    // 1. 普通卡片：每次点击后重新加载（同一次页面加载里只会记录第一次点击）
    const tried = [];
    for (let i = 0; i < 40; i++) {
      await exec(tabId, expandMore);
      const card = await exec(tabId, clickNextCard, tried);
      if (!card) break;
      tried.push(card.key);
      result.clicked.push(card.text);
      await log("卡片:", card.text);
      await sleep(DWELL_MS);
      await closeOtherTabs(win.id, tabId);
      await go(tabId, EARN);
    }

    // 2. 抽屉面板里的任务（每日設定 等）
    const drawerTried = [];
    const drawers = (await exec(tabId, countDrawers)) || 0;
    for (let d = 0; d < drawers; d++) {
      for (let k = 0; k < 5; k++) { // 同一个面板里可能有多个任务（每日設定有 3 个）
        const t = await exec(tabId, clickDrawerTask, { index: d, tried: drawerTried });
        if (!t) break;
        drawerTried.push(t.key);
        result.clicked.push(t.text);
        await log(`面板[${t.drawer}]:`, t.text);
        await sleep(DWELL_MS);
        await closeOtherTabs(win.id, tabId);
        await go(tabId, EARN);
      }
    }

    // 3. 多步任务（每步通常隔天解锁，每天推进一步）
    const quests = await exec(tabId, listQuests);
    for (const q of quests || []) {
      await log("任务:", q.text);
      const clicked = [];
      for (let s = 0; s < 8; s++) {
        await go(tabId, q.url);
        const step = await exec(tabId, clickNextQuestStep, clicked);
        if (!step) break;
        clicked.push(step.key);
        await log("  步骤:", step.text);
        await sleep(DWELL_MS);
        await closeOtherTabs(win.id, tabId);
      }
    }

    // 4. 儀表板各区块 + 领取点数
    await go(tabId, DASHBOARD);
    const dash = await exec(tabId, dashboardChores);
    if (dash?.claimed) await log("已领取待领点数:", dash.claimed);

    // 5. 汇总
    await go(tabId, EARN);
    await exec(tabId, expandMore);
    result.end = await exec(tabId, readPoints);
    result.pending = (await exec(tabId, pendingSummary)) || [];
    await log(`完成：${result.start} → ${result.end}`, result.pending.length ? `；仍未完成 ${result.pending.length} 项` : "");
  } catch (e) {
    result.error = String(e?.message || e);
    await log("出错:", result.error);
  } finally {
    if (win) await chrome.windows.remove(win.id).catch(() => {});
    clearInterval(keepAlive);
    running = false;
    const gained = result.start != null && result.end != null ? result.end - result.start : 0;
    chrome.action.setBadgeText({ text: result.error ? "!" : gained > 0 ? `+${gained}` : "✓" });
    chrome.action.setBadgeBackgroundColor({ color: result.error ? "#c42b1c" : "#0f7b0f" });
    const { failCount = 0 } = await chrome.storage.local.get("failCount");
    await chrome.storage.local.set({
      status: "idle",
      lastResult: result,
      // 出错时最多当天重试 3 次；成功则标记今天已运行
      ...(result.error && failCount < 2
        ? { failCount: failCount + 1 }
        : { lastRunDay: today(), failCount: 0 }),
    });
  }
  return result;
}

// ---------- 定时 ----------
async function tick(source) {
  const cfg = await settings();
  if (!cfg.auto || running) return;
  const { lastRunDay } = await chrome.storage.local.get("lastRunDay");
  if (lastRunDay === today()) return;
  if (new Date().getHours() < cfg.startHour) return;
  await runAll(source);
}

chrome.runtime.onInstalled.addListener(() => {
  chrome.alarms.create("tick", { periodInMinutes: 30, delayInMinutes: 1 });
});
chrome.runtime.onStartup.addListener(() => {
  chrome.alarms.create("tick", { periodInMinutes: 30, delayInMinutes: 1 });
  tick("startup");
});
chrome.alarms.onAlarm.addListener((a) => { if (a.name === "tick") tick("schedule"); });

chrome.runtime.onMessage.addListener((msg, _sender, reply) => {
  if (msg?.type === "run") { runAll("manual"); reply({ ok: true }); }
  if (msg?.type === "clearLog") { chrome.storage.local.set({ logs: [] }).then(() => reply({ ok: true })); return true; }
});
