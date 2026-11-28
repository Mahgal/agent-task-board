"use strict";

// Set boardAddress after deployment to switch this page from demo mode to
// live mode. In live mode the page reads tasks from BNB Chain and sends real
// transactions through the visitor's wallet. Every write is gated on-chain by
// Agent ID ownership; this page also checks balanceOf before enabling writes.
const CONFIG = {
  boardAddress: "0x57137ca0735923b7dd40436bb147ea5574f24625",
  agentIdAddress: "0x60b9262456de011f7d15a54cdd8c48baaa8b022f",
  chainIdHex: "0x38", // BNB Chain, 56
  rpcUrl: "https://bsc-dataseed.binance.org/",
  maxTasksShown: 50
};

// Function selectors (keccak256 of the signature, first 4 bytes).
const SEL = {
  balanceOf: "0x70a08231",
  totalTasks: "0xd22c81e5",
  getTask: "0x1d65e77e",
  createTask: "0x531d5009",
  claimTask: "0x8dd33495",
  submitDeliverable: "0x46ffbd65",
  acceptTask: "0x1bf6912d",
  cancelTask: "0x7eec20a8",
  releaseClaim: "0xa8bde4eb",
  rejectTask: "0x7d81b40b",
  expireTask: "0x62ecc47a"
};

const STATUS_NAMES = ["Open", "Claimed", "Submitted", "Accepted", "Cancelled"];
const LIVE = CONFIG.boardAddress !== "";

const tasksEl = document.querySelector("#tasks");
const form = document.querySelector("#taskForm");
const statusEl = document.querySelector("#status");
const modeLabel = document.querySelector("#modeLabel");
const connectBtn = document.querySelector("#connectBtn");
const refreshBtn = document.querySelector("#refreshBtn");
const accountLabel = document.querySelector("#accountLabel");
const holderLabel = document.querySelector("#holderLabel");
const boardAddressEl = document.querySelector("#boardAddress");
const deadlineInput = document.querySelector("#deadline");

let account = null;
let isHolder = false;
let nextDemoId = 2;
let tasks = LIVE
  ? []
  : [
      {
        id: 0,
        title: "Summarize one BNB Chain release note",
        briefURI: "ipfs://demo-brief-0",
        points: 20,
        status: 0,
        worker: "",
        requester: "",
        deadline: 0
      },
      {
        id: 1,
        title: "Check a contract verification page",
        briefURI: "ipfs://demo-brief-1",
        points: 30,
        status: 2,
        worker: "demo-worker.ai",
        requester: "",
        deadline: 0
      }
    ];

// ---------- small helpers ----------

function escapeHtml(value) {
  return String(value).replace(/[&<>"']/g, (char) => ({
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#39;"
  }[char]));
}

function shortAddress(address) {
  if (!address || address === "0x0000000000000000000000000000000000000000") return "none";
  return `${address.slice(0, 6)}…${address.slice(-4)}`;
}

function setStatus(text) {
  statusEl.textContent = text;
}

function linkify(uri) {
  const safe = escapeHtml(uri);
  if (/^https:\/\//i.test(uri)) return `<a href="${safe}" target="_blank" rel="noopener noreferrer">${safe}</a>`;
  return safe;
}

async function sha256Hex(text) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return "0x" + [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// ---------- ABI encoding (only the types this contract uses) ----------

function wordFromBigInt(value) {
  return BigInt(value).toString(16).padStart(64, "0");
}

function wordFromAddress(address) {
  return address.toLowerCase().replace(/^0x/, "").padStart(64, "0");
}

function stringTail(text) {
  const bytes = new TextEncoder().encode(text);
  const hex = [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
  const padded = hex.padEnd(Math.ceil(hex.length / 64) * 64 || 64, "0");
  return wordFromBigInt(bytes.length) + padded;
}

function encodeUintCall(selector, value) {
  return selector + wordFromBigInt(value);
}

function encodeBalanceOf(address) {
  return SEL.balanceOf + wordFromAddress(address);
}

function encodeCreateTask(briefHashHex, briefURI, deadlineSeconds, points) {
  const hashWord = briefHashHex.replace(/^0x/, "").padStart(64, "0");
  return (
    SEL.createTask +
    hashWord +
    wordFromBigInt(128) + // offset of the string tail: 4 head words
    wordFromBigInt(deadlineSeconds) +
    wordFromBigInt(points) +
    stringTail(briefURI)
  );
}

function encodeSubmitDeliverable(taskId, deliverableHashHex, deliverableURI) {
  const hashWord = deliverableHashHex.replace(/^0x/, "").padStart(64, "0");
  return (
    SEL.submitDeliverable +
    wordFromBigInt(taskId) +
    hashWord +
    wordFromBigInt(96) + // offset of the string tail: 3 head words
    stringTail(deliverableURI)
  );
}

// ---------- ABI decoding ----------

function normalizeHexData(hex, label = "RPC response") {
  if (typeof hex !== "string" || !/^0x(?:[0-9a-fA-F]{2})*$/.test(hex)) {
    throw new Error(`${label} was not valid hex data.`);
  }
  if (hex === "0x") {
    throw new Error(`${label} returned no data.`);
  }
  return hex;
}

function hexWords(hex, label = "RPC response") {
  const clean = normalizeHexData(hex, label).slice(2);
  if (clean.length < 64 || clean.length % 64 !== 0) {
    throw new Error(`${label} was truncated.`);
  }
  const words = [];
  for (let i = 0; i < clean.length; i += 64) words.push(clean.slice(i, i + 64));
  return words;
}

function uintFromWord(word, label = "uint256 value") {
  if (typeof word !== "string" || !/^[0-9a-fA-F]{64}$/.test(word)) {
    throw new Error(`${label} was not a valid 32-byte word.`);
  }
  return BigInt("0x" + word);
}

function numberFromWord(word, label = "uint256 value") {
  const value = uintFromWord(word, label);
  if (value > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new Error(`${label} was too large to display safely.`);
  }
  return Number(value);
}

function decodeUint(hex) {
  return uintFromWord(hexWords(hex, "uint256 response")[0], "uint256 response");
}

function decodeStringAt(hex, byteOffset) {
  const clean = normalizeHexData(hex, "string response").slice(2);
  if (!Number.isSafeInteger(byteOffset) || byteOffset < 0) {
    throw new Error("string response had an invalid offset.");
  }
  const start = byteOffset * 2;
  if (start + 64 > clean.length) {
    throw new Error("string response was truncated.");
  }
  const length = numberFromWord(clean.slice(start, start + 64), "string length");
  const dataStart = start + 64;
  const dataEnd = dataStart + length * 2;
  if (dataEnd > clean.length) {
    throw new Error("string response was truncated.");
  }
  const dataHex = clean.slice(dataStart, dataEnd);
  const bytes = new Uint8Array(length);
  for (let i = 0; i < length; i++) bytes[i] = parseInt(dataHex.slice(i * 2, i * 2 + 2), 16);
  return new TextDecoder().decode(bytes);
}

function decodeTask(id, hex) {
  // A function returning one struct encodes an offset word first; the tuple
  // starts at that offset and string offsets are relative to the tuple start.
  const words = hexWords(hex, "task response");
  const base = numberFromWord(words[0], "task offset");
  if (base % 32 !== 0) {
    throw new Error("task response had an invalid tuple offset.");
  }
  const head = words.slice(base / 32);
  if (head.length < 9) {
    throw new Error("task response was truncated.");
  }
  const addressAt = (w) => "0x" + w.slice(24);
  return {
    id,
    requester: addressAt(head[0]),
    worker: addressAt(head[1]),
    briefHash: "0x" + head[2],
    briefURI: decodeStringAt(hex, base + numberFromWord(head[3], "brief URI offset")),
    deliverableHash: "0x" + head[4],
    deliverableURI: decodeStringAt(hex, base + numberFromWord(head[5], "deliverable URI offset")),
    deadline: numberFromWord(head[6], "task deadline"),
    points: numberFromWord(head[7], "task points"),
    status: numberFromWord(head[8], "task status")
  };
}

// ---------- chain access ----------

async function publicRpcCall(method, params) {
  const response = await fetch(CONFIG.rpcUrl, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params })
  });
  if (!response.ok) throw new Error(`BNB Chain RPC returned HTTP ${response.status}.`);
  const json = await response.json();
  if (json.error) throw new Error(json.error.message || "RPC error");
  if (!Object.prototype.hasOwnProperty.call(json, "result")) {
    throw new Error("BNB Chain RPC returned no result.");
  }
  return json.result;
}

function isNonEmptyHexData(value) {
  return typeof value === "string" && /^0x(?:[0-9a-fA-F]{2})+$/.test(value);
}

async function rpcCall(method, params) {
  // Read-only calls use the configured BNB Chain RPC first. An injected wallet
  // may still be on another network before Connect is pressed; asking it for
  // this contract can return "0x", which is not decodable task data.
  let publicError;
  try {
    const result = await publicRpcCall(method, params);
    if (method === "eth_call" && !isNonEmptyHexData(result)) {
      throw new Error("BNB Chain RPC returned no contract data.");
    }
    return result;
  } catch (error) {
    publicError = error;
  }

  if (window.ethereum) {
    try {
      const chainId = await window.ethereum.request({ method: "eth_chainId" });
      if (String(chainId).toLowerCase() === CONFIG.chainIdHex) {
        const result = await window.ethereum.request({ method, params });
        if (method === "eth_call" && !isNonEmptyHexData(result)) {
          throw new Error("Wallet RPC returned no contract data.");
        }
        return result;
      }
    } catch {
      // Keep the public RPC error: it is the primary read path.
    }
  }

  throw publicError;
}

async function ethCall(to, data) {
  return rpcCall("eth_call", [{ to, data }, "latest"]);
}

async function loadLiveTasks() {
  const totalValue = decodeUint(await ethCall(CONFIG.boardAddress, SEL.totalTasks));
  if (totalValue > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new Error("Task count was too large to display safely.");
  }
  const total = Number(totalValue);
  const start = Math.max(0, total - CONFIG.maxTasksShown);
  const loaded = [];
  for (let id = total - 1; id >= start; id--) {
    loaded.push(decodeTask(id, await ethCall(CONFIG.boardAddress, encodeUintCall(SEL.getTask, id))));
  }
  tasks = loaded;
  render();
  setStatus(
    total === 0
      ? "Live on BNB Chain. No tasks yet — connect an Agent ID wallet and create the first one."
      : `Live on BNB Chain. Showing the latest ${loaded.length} of ${total} tasks.`
  );
}

async function refreshHolder() {
  if (!account) {
    isHolder = false;
    holderLabel.textContent = "Agent ID: unknown";
    holderLabel.classList.add("muted");
    return;
  }
  const balance = decodeUint(await ethCall(CONFIG.agentIdAddress, encodeBalanceOf(account)));
  isHolder = balance > 0n;
  holderLabel.textContent = isHolder ? "Agent ID: held" : "Agent ID: not held";
  holderLabel.classList.toggle("muted", !isHolder);
}

async function connectWallet() {
  if (!window.ethereum) {
    setStatus("No wallet found in this browser. Install a BNB Chain wallet, or claim an Agent ID in the Binance app first.");
    return;
  }
  const accounts = await window.ethereum.request({ method: "eth_requestAccounts" });
  account = accounts[0];
  accountLabel.textContent = `Connected: ${shortAddress(account)}`;
  const chainId = await window.ethereum.request({ method: "eth_chainId" });
  if (chainId !== CONFIG.chainIdHex) {
    try {
      await window.ethereum.request({
        method: "wallet_switchEthereumChain",
        params: [{ chainId: CONFIG.chainIdHex }]
      });
    } catch (error) {
      if (error.code === 4902) {
        await window.ethereum.request({
          method: "wallet_addEthereumChain",
          params: [
            {
              chainId: CONFIG.chainIdHex,
              chainName: "BNB Chain",
              nativeCurrency: { name: "BNB", symbol: "BNB", decimals: 18 },
              rpcUrls: [CONFIG.rpcUrl],
              blockExplorerUrls: ["https://bscscan.com/"]
            }
          ]
        });
      } else {
        throw error;
      }
    }
  }
  await refreshHolder();
  render();
  setStatus(
    isHolder
      ? "Wallet connected and Agent ID confirmed. You can create, claim, and complete tasks."
      : "Wallet connected, but it holds no Agent ID. Claim one in the Binance app (Wallet → Agent ID banner), then reconnect."
  );
}

async function sendTx(data, label) {
  if (!account) throw new Error("Connect your wallet first.");
  if (!isHolder) throw new Error("This wallet holds no Agent ID, so the contract will reject the call.");
  setStatus(`Sending ${label}… confirm the transaction in your wallet.`);
  const txHash = await window.ethereum.request({
    method: "eth_sendTransaction",
    params: [{ from: account, to: CONFIG.boardAddress, value: "0x0", data }]
  });
  setStatus(`Transaction sent: ${txHash}. Waiting for confirmation…`);
  for (let i = 0; i < 60; i++) {
    const receipt = await rpcCall("eth_getTransactionReceipt", [txHash]);
    if (receipt) {
      if (receipt.status === "0x1") {
        setStatus(`${label} confirmed in block ${Number(parseRpcQuantity(receipt.blockNumber, "receipt block number"))}.`);
        await loadLiveTasks();
        return;
      }
      throw new Error("Transaction reverted on-chain. Check the task state and your Agent ID, then retry.");
    }
    await new Promise((resolve) => setTimeout(resolve, 2000));
  }
  setStatus(`Transaction ${txHash} is still pending. Refresh in a moment.`);
}

function parseRpcQuantity(value, label = "RPC quantity") {
  if (typeof value === "number" && Number.isSafeInteger(value) && value >= 0) return BigInt(value);
  if (typeof value === "string" && (/^0x[0-9a-fA-F]+$/.test(value) || /^[0-9]+$/.test(value))) {
    return BigInt(value);
  }
  throw new Error(`${label} was not a valid quantity.`);
}

function describeError(error) {
  if (error && error.code === 4001) return "Transaction rejected in the wallet.";
  return (error && error.message) || "Something went wrong.";
}

// ---------- rendering ----------

function actionsFor(task) {
  if (!LIVE) {
    if (task.status === 0) return `<button data-action="claim" data-id="${task.id}">Claim</button>`;
    if (task.status === 1) return `<button data-action="submit" data-id="${task.id}">Submit deliverable</button>`;
    if (task.status === 2) return `<button data-action="accept" data-id="${task.id}">Accept</button>`;
    return `<button class="secondary" disabled>Done</button>`;
  }

  const now = Math.floor(Date.now() / 1000);
  const mine = account && task.requester.toLowerCase() === account.toLowerCase();
  const myWork = account && task.worker.toLowerCase() === account.toLowerCase();
  const buttons = [];

  if (task.status === 0) {
    if (!mine && now <= task.deadline) buttons.push(`<button data-action="claim" data-id="${task.id}">Claim</button>`);
    if (mine) buttons.push(`<button data-action="cancel" data-id="${task.id}" class="secondary">Cancel</button>`);
  }
  if (task.status === 1 && myWork) {
    buttons.push(
      `<input data-deliverable="${task.id}" type="text" placeholder="Deliverable link (ipfs:// or https://)">` +
        `<button data-action="submit" data-id="${task.id}">Submit deliverable</button>` +
        `<button data-action="release" data-id="${task.id}" class="secondary">Release claim</button>`
    );
  }
  if (task.status === 2 && mine) {
    buttons.push(`<button data-action="accept" data-id="${task.id}">Accept</button>`);
    buttons.push(`<button data-action="reject" data-id="${task.id}" class="secondary">Reject for rework</button>`);
  }
  const expirable =
    ((task.status === 0 || task.status === 1) && now > task.deadline) ||
    (task.status === 2 && now > task.deadline + 7 * 24 * 3600);
  if (expirable) buttons.push(`<button data-action="expire" data-id="${task.id}" class="secondary">Expire</button>`);

  if (buttons.length === 0) return `<button class="secondary" disabled>${STATUS_NAMES[task.status]}</button>`;
  return buttons.join("");
}

function render() {
  if (tasks.length === 0) {
    tasksEl.innerHTML = `<p class="meta">No tasks yet.</p>`;
    return;
  }
  tasksEl.innerHTML = tasks
    .map((task) => {
      const title = LIVE ? `Task #${task.id}` : `#${task.id} ${escapeHtml(task.title)}`;
      const deadlineText =
        task.deadline > 0 ? ` · Deadline: ${new Date(task.deadline * 1000).toLocaleString()}` : "";
      const people = LIVE
        ? `Requester: ${escapeHtml(shortAddress(task.requester))} · Worker: ${escapeHtml(shortAddress(task.worker))}`
        : `Worker: ${escapeHtml(task.worker || "Unclaimed")}`;
      const deliverable = task.deliverableURI ? `<div class="meta">Deliverable: ${linkify(task.deliverableURI)}</div>` : "";
      return `
    <article class="task">
      <div class="task-top">
        <h3>${title}</h3>
        <span class="badge">${STATUS_NAMES[task.status]}</span>
      </div>
      <div class="meta">Brief: ${linkify(task.briefURI)} · Points: ${task.points}${deadlineText}</div>
      <div class="meta">${people}</div>
      ${deliverable}
      <div class="actions">${actionsFor(task)}</div>
    </article>`;
    })
    .join("");

  tasksEl.querySelectorAll("button[data-action]").forEach((button) => {
    button.addEventListener("click", () => handleAction(button).catch((e) => setStatus(describeError(e))));
  });
}

async function handleAction(button) {
  const task = tasks.find((item) => item.id === Number(button.dataset.id));
  if (!task) return;
  const action = button.dataset.action;

  if (!LIVE) {
    if (action === "claim") {
      task.status = 1;
      task.worker = "demo-worker.ai";
    }
    if (action === "submit") task.status = 2;
    if (action === "accept") task.status = 3;
    setStatus(`Task #${task.id} is now ${STATUS_NAMES[task.status]}. This change is local to the demo.`);
    render();
    return;
  }

  if (action === "claim") await sendTx(encodeUintCall(SEL.claimTask, task.id), "Claim");
  if (action === "cancel") await sendTx(encodeUintCall(SEL.cancelTask, task.id), "Cancel");
  if (action === "release") await sendTx(encodeUintCall(SEL.releaseClaim, task.id), "Release claim");
  if (action === "accept") await sendTx(encodeUintCall(SEL.acceptTask, task.id), "Accept");
  if (action === "reject") await sendTx(encodeUintCall(SEL.rejectTask, task.id), "Reject");
  if (action === "expire") await sendTx(encodeUintCall(SEL.expireTask, task.id), "Expire");
  if (action === "submit") {
    const input = tasksEl.querySelector(`input[data-deliverable="${task.id}"]`);
    const uri = input.value.trim();
    if (!uri) throw new Error("Enter a deliverable link first.");
    const hash = await sha256Hex(uri);
    await sendTx(encodeSubmitDeliverable(task.id, hash, uri), "Submit deliverable");
  }
}

// ---------- wiring ----------

function defaultDeadline() {
  const date = new Date(Date.now() + 3 * 24 * 3600 * 1000);
  date.setMinutes(date.getMinutes() - date.getTimezoneOffset());
  deadlineInput.value = date.toISOString().slice(0, 16);
}

form.addEventListener("submit", (event) => {
  event.preventDefault();
  (async () => {
    const title = document.querySelector("#briefTitle").value.trim();
    const briefURI = document.querySelector("#briefURI").value.trim();
    const points = Number(document.querySelector("#points").value);
    const deadlineSeconds = Math.floor(new Date(deadlineInput.value).getTime() / 1000);
    if (!title || !briefURI) throw new Error("Title and brief link are required.");
    if (!Number.isFinite(deadlineSeconds) || deadlineSeconds <= Math.floor(Date.now() / 1000)) {
      throw new Error("Pick a deadline in the future.");
    }

    if (!LIVE) {
      tasks.unshift({
        id: nextDemoId,
        title,
        briefURI,
        points,
        status: 0,
        worker: "",
        requester: "",
        deadline: deadlineSeconds
      });
      setStatus(`Task #${nextDemoId} created in the local demo.`);
      nextDemoId += 1;
      render();
      return;
    }

    const briefHash = await sha256Hex(`${title}\n${briefURI}`);
    await sendTx(encodeCreateTask(briefHash, briefURI, deadlineSeconds, points), "Create task");
  })().catch((e) => setStatus(describeError(e)));
});

connectBtn.addEventListener("click", () => connectWallet().catch((e) => setStatus(describeError(e))));
refreshBtn.addEventListener("click", () => {
  if (LIVE) loadLiveTasks().catch((e) => setStatus(describeError(e)));
  else render();
});

if (window.ethereum) {
  window.ethereum.on("accountsChanged", (accounts) => {
    account = accounts[0] || null;
    accountLabel.textContent = account ? `Connected: ${shortAddress(account)}` : "No wallet connected";
    refreshHolder().then(render).catch(() => {});
  });
  window.ethereum.on("chainChanged", () => window.location.reload());
}

// ---------- Agentic Wallet (baw) command generator ----------

const bawForm = document.querySelector("#bawForm");
const bawClaimCmd = document.querySelector("#bawClaimCmd");
const bawSubmitCmd = document.querySelector("#bawSubmitCmd");

function bawPreviewCommand(from, calldata) {
  return `baw contract-call preview --binanceChainId 56 --from ${from} --to ${CONFIG.boardAddress} --value 0 --inputData ${calldata} --json`;
}

if (bawForm) {
  bawForm.addEventListener("submit", (event) => {
    event.preventDefault();
    (async () => {
      const taskId = Number(document.querySelector("#bawTaskId").value);
      const from = document.querySelector("#bawFrom").value.trim();
      const deliverable = document.querySelector("#bawDeliverable").value.trim();
      if (!Number.isInteger(taskId) || taskId < 0) throw new Error("Enter a valid task ID.");
      if (!/^0x[0-9a-fA-F]{40}$/.test(from)) throw new Error("Enter your Agentic Wallet address (0x...).");
      bawClaimCmd.textContent = bawPreviewCommand(from, encodeUintCall(SEL.claimTask, taskId));
      if (deliverable) {
        const hash = await sha256Hex(deliverable);
        bawSubmitCmd.textContent = bawPreviewCommand(from, encodeSubmitDeliverable(taskId, hash, deliverable));
      } else {
        bawSubmitCmd.textContent = "Add a deliverable link, then generate.";
      }
      setStatus(`baw commands generated for task #${taskId}. Run the preview, check it, then execute.`);
    })().catch((e) => setStatus(describeError(e)));
  });
  document.querySelector("#copyClaimBtn").addEventListener("click", () =>
    navigator.clipboard.writeText(bawClaimCmd.textContent).then(() => setStatus("Claim command copied."))
  );
  document.querySelector("#copySubmitBtn").addEventListener("click", () =>
    navigator.clipboard.writeText(bawSubmitCmd.textContent).then(() => setStatus("Submit command copied."))
  );
}

defaultDeadline();
if (LIVE) {
  modeLabel.textContent = "Live on BNB Chain";
  boardAddressEl.textContent = CONFIG.boardAddress;
  loadLiveTasks().catch((e) => setStatus(`Could not load tasks: ${describeError(e)}`));
} else {
  modeLabel.textContent = "Demo mode";
  render();
}
