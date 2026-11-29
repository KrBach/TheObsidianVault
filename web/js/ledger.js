// The ledger: changes Tally wants to make to the vault, waiting for the owner. A '!' in the top bar
// shows when something waits; it opens the list over the map. Nothing is written until the owner approves.
import { fill } from "./names.js";

const $ = (id) => document.getElementById(id);
let items = [];
let open = null;
let onLog = () => {};
let enabled = false;

function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text !== undefined) e.textContent = text;
  return e;
}

function kindLabel(op) {
  if (op.kind === "errand") return "errand";
  if (op.kind === "append") return op.section?.includes("coaching") ? "coaching line" : "log line";
  return op.kind === "create" ? "new note" : "note edit";
}

export const pendingCount = () => items.length;

function renderList(mode, size) {
  const list = $("ledger-list");
  list.replaceChildren();
  $("ledger-count").textContent = items.length > 1 ? String(items.length) : "";
  $("ledger-flag").hidden = !items.length;
  if (!items.length) {
    list.append(el("div", "dim", mode === "direct"
      ? "Nothing waiting. Log lines are written at once; note changes wait here."
      : "Nothing waiting for you."));
  }
  for (const op of items) {
    const row = el("button", "ledger-item" + (op.stale ? " stale" : ""));
    row.type = "button";
    row.append(el("span", "kind", kindLabel(op)), el("span", "file", op.file), el("span", "sum", op.summary || ""));
    row.addEventListener("click", () => show(op.id));
    list.append(row);
  }
  $("ledger-size").textContent = size || "";
}

function renderDiff(pre, op) {
  pre.replaceChildren();
  if (op.stale) { pre.append(el("span", "del", op.diff)); return; }
  if (op.kind === "errand") { pre.append(el("span", "", op.diff)); return; }
  for (const line of op.diff.split("\n")) {
    if (line.startsWith("---") || line.startsWith("+++")) continue;
    const cls = line.startsWith("+") ? "add" : line.startsWith("-") ? "del" : line.startsWith("@@") ? "hunk" : "";
    pre.append(el("span", cls, line + "\n"));
  }
}

function show(id) {
  const op = items.find((o) => o.id === id);
  if (!op) return close();
  open = id;
  $("ledger-pop").hidden = true;
  const box = $("review");
  box.hidden = false;
  $("review-title").textContent = `${kindLabel(op)} · ${op.file}`;
  const errand = op.kind === "errand";
  const est = errand && op.estimate != null
    ? ` · projected about $${Number(op.estimate).toFixed(2)} (${op.estimate_runs ? `average of ${op.estimate_runs}` : "starting guess"}; an estimate from API prices)`
    : "";
  $("review-why").textContent = (op.summary || "") + est;
  renderDiff($("review-diff"), op);
  $("review-approve").disabled = !!op.stale;
  $("review-approve").textContent = errand ? "Run now" : "Approve and write";
  $("review-schedule").hidden = !errand;
  $("review-schedule").disabled = !!op.stale;
  $("review-msg").textContent = op.stale ? fill("This change no longer applies. Reject it and ask Tally again.") : "";
}

export function close() {
  const was = open;
  open = null;
  $("review").hidden = true;
  // back to the list if more pages wait; otherwise close everything
  if (was && items.some((o) => o.id !== was)) openList();
  else $("ledger-pop").hidden = true;
}

export function openList() {
  if (!enabled) return false;
  open = null;
  $("review").hidden = true;
  $("ledger-pop").hidden = false;
  refresh();
  return true;
}

export function isOpen() { return open !== null || !$("ledger-pop").hidden; }

async function decide(action, when = "now") {
  if (!open) return;
  const id = open;
  $("review-approve").disabled = $("review-reject").disabled = $("review-schedule").disabled = true;
  try {
    const r = await fetch(`/api/pending/${id}/${action}`, {
      method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ when }),
    });
    const data = await r.json();
    if (data.ok) {
      onLog(action === "approve" ? `You sign the ledger. ${data.message}` : "You strike the entry out. Nothing was written.", "action");
      if (action === "approve") window.dispatchEvent(new CustomEvent("vault:errands"));
      open = null;
      $("review").hidden = true;
      await refresh();
      if (items.length) openList();
      return;
    } else {
      $("review-msg").textContent = data.error;
      onLog(`The ledger would not take that: ${data.error}`, "err"); // also below, where it cannot be missed
    }
  } finally {
    $("review-reject").disabled = false;
    await refresh();
  }
}

// The queue: errands approved "when there's room". They start on their own, one at a time, when the
// projected cost fits the block budget and the daily cap; the owner sets the order with ▲ and ▼.
function renderQueue(q) {
  const box = $("ledger-queue");
  box.replaceChildren();
  if (!q || (!q.running.length && !q.scheduled.length)) return;
  box.append(el("div", "dim small", "QUEUE · " + q.usage));
  for (const r of q.running) {
    const row = el("div", "ledger-item");
    row.append(el("span", "kind", `running · ${r.kind}`), el("span", "file", r.title),
      el("span", "sum", `started ${r.started}, projected about $${r.estimate.toFixed(2)}`));
    box.append(row);
  }
  q.scheduled.forEach((r, i) => {
    const row = el("div", "ledger-item queue-item");
    const why = r.waiting ? `waiting for room, next check at ${r.next_check}: ${r.waiting}`
      : r.next_check ? `next check at ${r.next_check}` : "waiting for the first check";
    const basis = r.estimate_runs ? `average of ${r.estimate_runs}` : "starting guess";
    const text = el("div", "queue-text");
    text.append(el("span", "kind", `${r.place}. scheduled · ${r.kind}${r.interrupted ? " · back after a restart" : ""}`),
      el("span", "file", r.title), el("span", "sum", `about $${r.estimate.toFixed(2)} (${basis}) · ${why}`));
    const moves = el("div", "queue-moves");
    for (const [dir, label] of [["up", "▲"], ["down", "▼"]]) {
      const b = el("button", "", label);
      b.type = "button";
      b.title = dir === "up" ? "Start this one sooner" : "Start this one later";
      b.disabled = dir === "up" ? i === 0 : i === q.scheduled.length - 1;
      b.addEventListener("click", async () => {
        const res = await fetch(`/api/queue/${r.id}/${dir}`, { method: "POST" }).then((x) => x.json()).catch(() => ({}));
        if (res.ok) renderQueue(res); else onLog(`The queue would not move: ${res.error || "no answer"}`, "err");
      });
      moves.append(b);
    }
    // EXECUTE NOW: only on approved errands waiting here (the server sets can_run_now); it skips the
    // budget, the cap and the order, with the same checks as "run now", after one line of confirmation.
    if (r.can_run_now) {
      const go = el("button", "queue-now", "EXECUTE NOW");
      go.type = "button";
      go.title = "Start this one at once, skipping the budget check and the queue order";
      go.addEventListener("click", async () => {
        if (!window.confirm(r.confirm)) return;
        const res = await fetch(`/api/queue/${r.id}/now`, { method: "POST" }).then((x) => x.json()).catch(() => ({}));
        if (res.ok) { renderQueue(res); onLog(res.message, "action"); }
        else onLog(`The errand did not start: ${res.error || "no answer"}`, "err");
      });
      moves.append(go);
    }
    row.append(text, moves);
    box.append(row);
  });
}

export async function refresh() {
  try {
    const r = await fetch("/api/pending");
    const data = await r.json();
    items = data.pending;
    renderList(data.mode, data.size);
    if (open) show(open);
    fetch("/api/queue").then((x) => (x.ok ? x.json() : null)).then(renderQueue).catch(() => {});
    return items.length;
  } catch {
    return 0;
  }
}

export function initLedger(mode, log) {
  onLog = log;
  if (mode === "off") return;
  enabled = true;
  $("ledger-flag").addEventListener("click", openList);
  $("ledger-close").addEventListener("click", () => { $("ledger-pop").hidden = true; });
  $("review-approve").addEventListener("click", () => decide("approve"));
  $("review-schedule").addEventListener("click", () => decide("approve", "room"));
  $("review-reject").addEventListener("click", () => decide("reject"));
  $("review-close").addEventListener("click", close);
  refresh();
}
