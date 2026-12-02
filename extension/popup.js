const $ = (id) => document.getElementById(id);
const DEFAULTS = { auto: true, startHour: 8, minimized: false };

async function render() {
  const { settings, lastResult, logs = [], status } = await chrome.storage.local.get(["settings", "lastResult", "logs", "status"]);
  const cfg = { ...DEFAULTS, ...settings };
  $("auto").checked = cfg.auto;
  $("startHour").value = cfg.startHour;
  $("minimized").checked = cfg.minimized;
  const busy = status === "running";
  $("run").disabled = busy;
  $("status").textContent = busy ? "运行中…（约 3–5 分钟）" : "";
  if (lastResult) {
    $("last").textContent = `${lastResult.date}（${lastResult.reason === "manual" ? "手动" : "自动"}）`;
    const { start, end } = lastResult;
    $("points").textContent = start != null && end != null ? `${end.toLocaleString()}（+${end - start}）` : "—";
    $("error").textContent = lastResult.error || "";
    $("pendingBox").hidden = !lastResult.pending?.length;
    $("pending").replaceChildren(...(lastResult.pending || []).map((t) => Object.assign(document.createElement("li"), { textContent: t })));
  }
  $("log").textContent = logs.slice(-80).join("\n");
  $("log").scrollTop = $("log").scrollHeight;
}

async function save() {
  const startHour = Math.min(23, Math.max(0, Number($("startHour").value) || 0));
  await chrome.storage.local.set({ settings: { auto: $("auto").checked, startHour, minimized: $("minimized").checked } });
}

$("run").onclick = () => chrome.runtime.sendMessage({ type: "run" }).then(render);
$("clear").onclick = () => chrome.runtime.sendMessage({ type: "clearLog" }).then(render);
for (const id of ["auto", "startHour", "minimized"]) $(id).onchange = save;
chrome.storage.onChanged.addListener(render);
render();
