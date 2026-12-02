const $ = (id) => document.getElementById(id);
// 与 background.js 的 DEFAULTS 保持一致
const DEFAULTS = {
  auto: true, startHour: 8, minimized: false, dwellSec: 6, notify: true,
  tasks: { cards: true, drawers: true, quests: true, dashboard: true },
};
const li = (t) => Object.assign(document.createElement("li"), { textContent: t });

async function load() {
  const { settings = {} } = await chrome.storage.local.get("settings");
  return { ...DEFAULTS, ...settings, tasks: { ...DEFAULTS.tasks, ...settings.tasks } };
}

async function render() {
  const { lastResult, logs = [], status, progress } = await chrome.storage.local.get(["lastResult", "logs", "status", "progress"]);
  const cfg = await load();
  $("auto").checked = cfg.auto;
  $("startHour").value = cfg.startHour;
  $("dwellSec").value = cfg.dwellSec;
  $("notify").checked = cfg.notify;
  $("minimized").checked = cfg.minimized;
  for (const el of document.querySelectorAll("[data-task]")) el.checked = cfg.tasks[el.dataset.task];

  const busy = status === "running";
  $("run").disabled = busy;
  $("stop").hidden = !busy;
  $("progress").textContent = busy ? `运行中：${progress || "…"}` : "";

  if (lastResult) {
    $("last").textContent = `${lastResult.date}（${lastResult.reason === "manual" ? "手动" : "自动"}）`;
    const { start, end } = lastResult;
    $("points").textContent = start != null && end != null ? `${end.toLocaleString()}（+${end - start}）` : "—";
    $("today").textContent = lastResult.todayPoints ?? "—";
    $("error").textContent = lastResult.error || "";
    $("streakBox").hidden = !lastResult.streaks?.length;
    $("streaks").replaceChildren(...(lastResult.streaks || []).map((s) => li(`${s.title}：${s.progress}`)));
    $("pendingBox").hidden = !lastResult.pending?.length;
    $("pending").replaceChildren(...(lastResult.pending || []).map(li));
  }
  $("log").textContent = logs.slice(-80).join("\n");
  $("log").scrollTop = $("log").scrollHeight;
}

async function save() {
  const clamp = (v, lo, hi, d) => Math.min(hi, Math.max(lo, Number.isFinite(+v) && v !== "" ? +v : d));
  const tasks = {};
  for (const el of document.querySelectorAll("[data-task]")) tasks[el.dataset.task] = el.checked;
  await chrome.storage.local.set({
    settings: {
      auto: $("auto").checked,
      startHour: clamp($("startHour").value, 0, 23, DEFAULTS.startHour),
      dwellSec: clamp($("dwellSec").value, 2, 60, DEFAULTS.dwellSec),
      notify: $("notify").checked,
      minimized: $("minimized").checked,
      tasks,
    },
  });
}

$("run").onclick = () => chrome.runtime.sendMessage({ type: "run" }).then(render);
$("stop").onclick = () => chrome.runtime.sendMessage({ type: "stop" }).then(render);
$("clear").onclick = () => chrome.runtime.sendMessage({ type: "clearLog" }).then(render);
for (const el of document.querySelectorAll("input")) el.onchange = save;
chrome.storage.onChanged.addListener(render);
render();
