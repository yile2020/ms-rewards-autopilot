// Microsoft Rewards 每日任务自动点击（ego-browser 运行）
// 用法：bash rewards.sh run；只读检查：bash rewards.sh check
// 原理：在已登录的 ego-browser 里打开 rewards.bing.com/earn，
//       把所有带 "+N" 点数、未完成、未锁定的卡片逐个点开（点开即记为完成），再关掉弹出的标签页。

const EARN_URL = "https://rewards.bing.com/earn";
const MAX_CLICKS = 40;
const DWELL_MS = 6000; // 每个任务页停留时间

const log = (...a) => console.log(new Date().toLocaleTimeString(), ...a);
const checkOnly = new URL(import.meta.url).searchParams.has("check");
const createSpace = typeof createTaskSpace === "function" ? createTaskSpace : taskSpace;
const task = await createSpace(`bing rewards ${checkOnly ? "check" : "auto"} ${Date.now()}`);
const page = task.page("p1");

async function openEarn() {
  await page.goto(EARN_URL, { timeout: 60000 });
  // 从睡眠唤醒后首次加载可能较慢，等实际内容出现。
  await page.waitForFunction(
    () => location.hostname !== "rewards.bing.com" || !!document.querySelector("#moreactivities a[href]"),
    undefined,
    { timeout: 13000 },
  ).catch(() => {});
  const host = await page.evaluate(() => location.hostname);
  if (host !== "rewards.bing.com") {
    throw new Error(`未登录 Rewards（被跳转到 ${host}），请先在 ego 浏览器里登录 https://rewards.bing.com`);
  }
  if (checkOnly) return;
  // 展开"顯示更多"
  for (let i = 0; i < 3; i++) {
    const has = await page.evaluate(() => {
      document.querySelectorAll("[data-auto-more]").forEach((e) => e.removeAttribute("data-auto-more"));
      const b = [...document.querySelectorAll("button")].find((b) => /顯示更多|显示更多|Show more/i.test(b.innerText));
      b?.setAttribute("data-auto-more", "1");
      return !!b;
    });
    if (!has) break;
    await page.click("[data-auto-more='1']").catch(() => {});
    await page.waitForTimeout(1200);
  }
}

async function readStatus() {
  return page.evaluate(() => {
    const btn = [...document.querySelectorAll("button[aria-label]")].find((b) => /點|点|积分|points/i.test(b.getAttribute("aria-label")));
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

async function runTasks() {
  log("开始", await readStatus());

  const tried = [];
  const results = [];
  let recheck = 0;
  for (let i = 0; i < MAX_CLICKS; i++) {
    let card = await markNextCard(tried);
    if (!card && recheck < 2) {
      // 找不到时再等一下、重新加载确认一次，避免页面没渲染完就提前结束
      recheck++;
      await page.waitForTimeout(5000);
      await openEarn();
      card = await markNextCard(tried);
    }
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
        .filter((t) => t && !/顯示更多|显示更多|Show more/i.test(t)),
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
          if (!/\+\s*\d+/.test(t) || /已完成|Completed/i.test(t) || a.getAttribute("data-disabled") === "true") continue;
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
      .filter((a) => /\+\s*\d+/.test(a.innerText) && !/已完成|Completed/i.test(a.innerText))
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
      const marked = await page.evaluate(() => {
        document.querySelectorAll("[data-auto-close]").forEach((e) => e.removeAttribute("data-auto-close"));
        const b = [...document.querySelectorAll("[role=dialog] button")]
          .find((b) => /關閉|关闭|Close/i.test(b.getAttribute("aria-label") || b.innerText));
        b?.setAttribute("data-auto-close", "1");
        return !!b;
      });
      const esc = () => page.press("body", "Escape").catch(() => {});
      if (marked) await page.click("[data-auto-close='1']", { label: "close dialog" }).catch(esc);
      else await esc();
      await page.waitForTimeout(800);
    }
  }
  const SECTIONS = [
    "您的進度", "每日設定", "您的活動", "精選兌換", "成就", "您的權益",
    "您的进度", "每日设置", "您的活动", "精选兑换", "您的权益",
    "Your progress", "Daily set", "Your activity", "Achievements",
  ];
  // 只点当前语言页面上真实存在的区块
  const present = await page.evaluate((names) => names.filter((n) => document.querySelector(`button[aria-label="${n}"]`)), SECTIONS);
  for (const n of present) {
    await closeDialog();
    await page.click(`button[aria-label="${n}"]`, { label: "open section" }).catch(() => {});
    await page.waitForTimeout(1200);
  }
  await closeDialog();
  const claimable = await page.evaluate(() => {
    const b = [...document.querySelectorAll("button")].find((b) => /準備好領取|准备好领取|Ready to claim/i.test(b.innerText));
    b?.setAttribute("data-auto-claim", "open");
    return b?.innerText.match(/\d[\d,]*/)?.[0];
  });
  if (claimable && claimable !== "0") {
    await page.click("[data-auto-claim='open']", { label: "open claim panel" }).catch(() => {});
    await page.waitForTimeout(2000);
    await page.evaluate(() => {
      [...document.querySelectorAll("button")]
        .find((b) => /領取點數|领取积分|领取点数|Claim points/i.test(b.getAttribute("aria-label") || b.innerText))
        ?.setAttribute("data-auto-claim", "confirm");
    });
    await page.click("[data-auto-claim='confirm']", { label: "claim points" })
      .then(() => log("已领取待领点数:", claimable))
      .catch((e) => log("领取失败:", e.message));
    await page.waitForTimeout(3000);
  }
  return { cards: results.length, drawers: drawerTried.length, quests: quests.length };
}

// 网页任务和只读检查共用自检，读不到有效内容时不报告成功。
async function report() {
  const check = await page.evaluate(() => {
    const norm = (s) => s.replace(/\s+/g, " ").trim();
    // 今天的點數
    const label = [...document.querySelectorAll("p")].find((p) => /^((?:今天的|今日)(?:點數|积分|点数|積分)|Today['’]s points)$/i.test(p.textContent.trim()));
    const todayBox = label?.closest("button") || label?.parentElement?.parentElement;
    const today = todayBox?.innerText.replace(label.textContent, "").match(/\d[\d,]*/)?.[0] ?? "?";
    // 連續達標进度，例如 "每日設定連續達標 活動: 3/3"
    const streaks = [...document.querySelectorAll("[role=group] button")]
      .map((b) => {
        const lines = b.innerText.split("\n").map((s) => s.trim()).filter(Boolean);
        const p = lines.find((l) => /[:：]\s*\d+\s*\/\s*\d+/.test(l));
        if (!p) return null;
        const [, a, n] = p.match(/(\d+)\s*\/\s*(\d+)/);
        return { title: lines[0], progress: p, done: Number(a) >= Number(n) };
      })
      .filter(Boolean);
    // 繼續賺取卡片
    const cards = [...document.querySelectorAll("#moreactivities a[href], #moreactivities [data-rac][href]")]
      .map((a) => norm(a.innerText))
      .filter((t) => /\+\s*\d+|已完成|Completed/i.test(t) && !/需要.*(會員|会员)|Requires/i.test(t));
    const cardsDone = cards.filter((t) => /已完成|Completed/i.test(t)).length;
    const cardsLeft = cards.filter((t) => !/已完成|Completed/i.test(t)).map((t) => t.slice(0, 40));
    // 多步任务进度
    const quests = [...document.querySelectorAll("a[href*='/earn/quest/']")]
      .map((a) => norm(a.innerText))
      .filter((t) => /\+\s*[\d,]+/.test(t))
      .map((t) => ({ text: t.replace(/\s*\d+\/\d+\s*工作.*/, "").slice(0, 40), progress: t.match(/\d+\/\d+\s*工作/)?.[0] ?? "" }));
    return { today, streaks, cardsDone, cardsLeft, quests };
  });
  log("===== 自检 =====");
  log(`今天的点数: ${check.today}`);
  // 一张卡片都没读到，多半是没登录或页面改版，不能算完成
  const noCards = !check.cardsDone && !check.cardsLeft.length;
  log(`${check.cardsLeft.length || noCards ? "⚠️" : "✅"} 繼續賺取卡片: 已完成 ${check.cardsDone} 个` +
    (noCards ? "（没有读到任何卡片，请检查登录状态或页面是否改版）" : "") +
    (check.cardsLeft.length ? `，未完成 ${check.cardsLeft.length} 个: ${check.cardsLeft.join(" | ")}` : ""));
  for (const s of check.streaks) {
    // App 签到不在网页上做：Windows 由随后的手机部分完成，其他系统需手动
    const manual = /應用程式|应用程序|應用|应用|簽到|签到|\bapp\b|check-?in/i.test(s.title + s.progress);
    log(`${s.done ? "✅" : manual ? "➖" : "⚠️"} ${s.title}: ${s.progress}${!s.done && manual ? "（网页做不了，由手机部分签到）" : ""}`);
  }
  for (const q of check.quests) log(`ℹ️ 任务 ${q.text}: ${q.progress}（后续步骤通常每天解锁一步）`);
  if (noCards && check.today === "?" && !check.streaks.length && !check.quests.length) {
    throw new Error("没有读到 Rewards 进度，请检查登录、网络或页面布局");
  }
}

try {
  await openEarn();
  if (checkOnly) {
    await report();
  } else {
    const counts = await runTasks();
    await openEarn();
    log("结束", await readStatus());
    await report();
    log(`本次点击: 卡片 ${counts.cards} 个，面板任务 ${counts.drawers} 个，检查多步任务 ${counts.quests} 个`);
  }
} finally {
  // 定时任务遇到断网也要释放本次创建的页面，避免每次重试都留下一个窗口。
  await task.finish({ keep: [] });
}
