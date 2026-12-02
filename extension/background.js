import {
  readPoints, readTodayPoints, readStreaks, expandMore, clickNextCard, countDrawers, clickDrawerTask,
  listQuests, clickNextQuestStep, dashboardChores, pendingSummary,
} from "./tasks.js";

const EARN = "https://rewards.bing.com/earn";
const DASHBOARD = "https://rewards.bing.com/dashboard";
export const DEFAULTS = {
  auto: true,          // 每天自动运行
  startHour: 8,        // 不早于几点
  minimized: false,    // 最小化窗口运行
  dwellSec: 6,         // 每个任务页停留秒数
  notify: true,        // 运行结束发系统通知
  tasks: { cards: true, drawers: true, quests: true, dashboard: true },
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const today = () => new Date().toLocaleDateString("sv"); // YYYY-MM-DD 本地日期

async function settings() {
  const { settings = {} } = await chrome.storage.local.get("settings");
  return { ...DEFAULTS, ...settings, tasks: { ...DEFAULTS.tasks, ...settings.tasks } };
}

async function log(...parts) {
  const line = `${new Date().toLocaleTimeString()} ${parts.join(" ")}`;
  console.log(line);
  const { logs = [] } = await chrome.storage.local.get("logs");
  logs.push(line);
  await chrome.storage.local.set({ logs: logs.slice(-300) });
}

async function progress(text) {
  await chrome.storage.local.set({ progress: text });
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
let stopRequested = false;

export async function runAll(reason = "manual") {
  if (running) return { skipped: "already running" };
  running = true;
  stopRequested = false;
  const keepAlive = setInterval(() => chrome.runtime.getPlatformInfo(), 20000);
  const cfg = await settings();
  const dwell = Math.max(2, cfg.dwellSec) * 1000;
  let win;
  const result = { date: today(), reason, clicked: [], start: null, end: null, todayPoints: null, streaks: [], pending: [], error: null };
  const checkStop = () => { if (stopRequested) throw new Error("已手动停止"); };
  // 点击一项后：停留、关闭弹出的标签页、回到 earn 页重新加载
  const afterClick = async (tabId, backUrl) => {
    await sleep(dwell);
    await closeOtherTabs(win.id, tabId);
    if (backUrl) await go(tabId, backUrl);
    checkStop();
  };
  await chrome.storage.local.set({ status: "running" });
  chrome.action.setBadgeText({ text: "…" });
  try {
    await log(`== 开始运行 (${reason}) ==`);
    await progress("打开 Rewards 页面");
    win = await chrome.windows.create({
      url: EARN, focused: false,
      ...(cfg.minimized ? { state: "minimized" } : { width: 1280, height: 900 }),
    });
    const tabId = win.tabs[0].id;
    await waitComplete(tabId);
    await sleep(3000);
    let host;
    try {
      host = await exec(tabId, () => location.hostname);
    } catch (e) {
      // Edge 内置把 rewards.bing.com / bing.com 列为不可注入页面，扩展无法在其上运行
      if (/cannot be scripted/i.test(String(e?.message))) {
        await chrome.storage.local.set({ settings: { ...cfg, auto: false } });
        throw new Error("Edge 禁止扩展操作 rewards.bing.com（浏览器内置限制），请在 Chrome 中使用本扩展。已自动关闭\"每天自动运行\"。");
      }
      throw e;
    }
    if (host !== "rewards.bing.com") throw new Error("未登录 Rewards（被跳转到 " + host + "），请先在 Edge 里登录 rewards.bing.com");
    result.start = await exec(tabId, readPoints);
    await log("当前点数:", result.start);

    // 1. 普通卡片：每次点击后重新加载（同一次页面加载里只会记录第一次点击）
    if (cfg.tasks.cards) {
      const tried = [];
      for (let i = 0; i < 40; i++) {
        await exec(tabId, expandMore);
        const card = await exec(tabId, clickNextCard, tried);
        if (!card) break;
        tried.push(card.key);
        result.clicked.push(card.text);
        await progress(`卡片 ${i + 1}：${card.text}`);
        await log("卡片:", card.text);
        await afterClick(tabId, EARN);
      }
    }

    // 2. 抽屉面板里的任务（每日設定 等）
    if (cfg.tasks.drawers) {
      const drawerTried = [];
      const drawers = (await exec(tabId, countDrawers)) || 0;
      for (let d = 0; d < drawers; d++) {
        for (let k = 0; k < 5; k++) { // 同一个面板里可能有多个任务（每日設定有 3 个）
          const t = await exec(tabId, clickDrawerTask, { index: d, tried: drawerTried });
          if (!t) break;
          drawerTried.push(t.key);
          result.clicked.push(t.text);
          await progress(`面板 ${t.drawer}：${t.text}`);
          await log(`面板[${t.drawer}]:`, t.text);
          await afterClick(tabId, EARN);
        }
      }
    }

    // 3. 多步任务（每步通常隔天解锁，每天推进一步）
    if (cfg.tasks.quests) {
      await go(tabId, EARN);
      const quests = (await exec(tabId, listQuests)) || [];
      for (const q of quests) {
        await log("任务:", q.text);
        const clicked = [];
        for (let s = 0; s < 8; s++) {
          await go(tabId, q.url);
          const step = await exec(tabId, clickNextQuestStep, clicked);
          if (!step) break;
          clicked.push(step.key);
          await progress(`任务 ${q.text.slice(0, 20)}：${step.text}`);
          await log("  步骤:", step.text);
          await afterClick(tabId, null);
        }
      }
    }

    // 4. 儀表板各区块 + 领取点数
    if (cfg.tasks.dashboard) {
      await progress("儀表板 / 领取点数");
      await go(tabId, DASHBOARD);
      const dash = await exec(tabId, dashboardChores);
      if (dash?.claimed) await log("已领取待领点数:", dash.claimed);
    }

    // 5. 汇总
    await progress("汇总结果");
    await go(tabId, EARN);
    await exec(tabId, expandMore);
    result.end = await exec(tabId, readPoints);
    result.todayPoints = await exec(tabId, readTodayPoints);
    result.streaks = (await exec(tabId, readStreaks)) || [];
    result.pending = (await exec(tabId, pendingSummary)) || [];
    await log(`完成：${result.start} → ${result.end}，今天共 ${result.todayPoints ?? "?"} 点`,
      result.pending.length ? `；仍未完成 ${result.pending.length} 项` : "");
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
    const stopped = result.error === "已手动停止";
    await chrome.storage.local.set({
      status: "idle",
      progress: "",
      lastResult: result,
      // 出错时当天最多再重试 2 次；成功（或手动停止）则标记今天已运行
      ...(result.error && !stopped && failCount < 2
        ? { failCount: failCount + 1 }
        : { lastRunDay: today(), failCount: 0 }),
    });
    if (cfg.notify) {
      chrome.notifications.create("run-" + Date.now(), {
        type: "basic",
        iconUrl: "icons/icon128.png",
        title: result.error ? "Rewards 运行出错" : `Rewards 完成 +${gained}`,
        message: result.error
          || `点数 ${result.end?.toLocaleString() ?? "?"}，今天共 ${result.todayPoints ?? "?"} 点` + (result.pending.length ? `；${result.pending.length} 项待之后解锁` : ""),
      });
    }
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

const ensureAlarm = () => chrome.alarms.create("tick", { periodInMinutes: 30, delayInMinutes: 1 });
chrome.runtime.onInstalled.addListener(ensureAlarm);
chrome.runtime.onStartup.addListener(() => { ensureAlarm(); tick("startup"); });
chrome.alarms.onAlarm.addListener((a) => { if (a.name === "tick") tick("schedule"); });

chrome.runtime.onMessage.addListener((msg, _sender, reply) => {
  if (msg?.type === "run") { runAll("manual"); reply({ ok: true }); }
  if (msg?.type === "stop") { stopRequested = true; reply({ ok: true }); }
  if (msg?.type === "clearLog") { chrome.storage.local.set({ logs: [] }).then(() => reply({ ok: true })); return true; }
});
