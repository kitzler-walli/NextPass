// NextPass browser extension popup. Talks to the running NextPass app on
// 127.0.0.1 (the browser marks these requests with this extension's origin,
// which NextPass checks); the app holds the vault and decides what this
// extension may see.
//
// Protocol v2: pairing agrees on a secret with ECDH (P-256) and HKDF; the
// secret never travels over the connection. Every request carries an
// HMAC-SHA256 over its exact bytes and every answer one bound to the
// request's random nonce, so neither side can be impersonated by a process
// listening on the port. Mirrored in BrowserBridgeCrypto.swift.
//
// The secret is a non-extractable CryptoKey kept in IndexedDB, so a pairing
// survives browser restarts and no script can read the key's bytes.

const ENDPOINT = "http://127.0.0.1:19735/";
const PROTOCOL_VERSION = 2;
const HKDF_INFO = "NextPass browser bridge v2";
const content = document.getElementById("content");
const databaseLabel = document.getElementById("database");
const footer = document.getElementById("connection");

/// { clientId, secret: CryptoKey (HMAC, not extractable) } or null.
let pairing = null;
let activeTab;
let entries = [];
/// The tab's site when `entries` was listed; a fill goes nowhere else.
let entriesSite;
/// Why the last fill could not reach the page, if the browser refused it.
let fillError;
/// What the fill found in each frame it ran in, shown when nothing was filled.
let frameReports = [];
let selectedIndex = 0;

const encoder = new TextEncoder();
const toBase64 = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes)));
const fromBase64 = (text) => Uint8Array.from(atob(text), (char) => char.charCodeAt(0));
const hex = (bytes) => [...new Uint8Array(bytes)].map((byte) => byte.toString(16).padStart(2, "0")).join("");

async function post(body) {
  const response = await fetch(ENDPOINT, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ v: PROTOCOL_VERSION, ...body }),
  });
  if (!response.ok) throw new Error(`NextPass answered ${response.status}.`);
  return response.json();
}

async function hmac(key, label, message) {
  return toBase64(await crypto.subtle.sign("HMAC", key, encoder.encode(`${label}|${message}`)));
}

async function hmacValid(key, label, message, mac) {
  try {
    return await crypto.subtle.verify("HMAC", key, fromBase64(mac), encoder.encode(`${label}|${message}`));
  } catch {
    return false;
  }
}

function nonce() {
  return toBase64(crypto.getRandomValues(new Uint8Array(16)));
}

/// Sends an authenticated request and returns NextPass's answer once its
/// signature checks out. Unpaired (or unverifiable) answers come back as
/// `{ ok: false, error }` so callers handle them like any refusal.
async function send(message) {
  if (!pairing) return { ok: false, error: "unpaired" };
  const requestNonce = nonce();
  const payload = JSON.stringify({ ...message, nonce: requestNonce, ts: Date.now() });
  const response = await post({
    clientId: pairing.clientId,
    payload,
    mac: await hmac(pairing.secret, "req", payload),
  });
  if (typeof response.payload !== "string" || typeof response.mac !== "string") {
    if (response.error === "unpaired") await forgetPairing();
    return { ok: false, error: response.error ?? "badResponse" };
  }
  if (!(await hmacValid(pairing.secret, `res|${requestNonce}`, response.payload, response.mac))) {
    return { ok: false, error: "badSignature" };
  }
  return JSON.parse(response.payload);
}

/// Runs one request on the IndexedDB store holding the pairing.
function pairingStore(mode, run) {
  return new Promise((resolve, reject) => {
    const open = indexedDB.open("nextpass", 1);
    open.onupgradeneeded = () => open.result.createObjectStore("pairing");
    open.onerror = () => reject(open.error);
    open.onsuccess = () => {
      const database = open.result;
      const transaction = database.transaction("pairing", mode);
      const request = run(transaction.objectStore("pairing"));
      transaction.oncomplete = () => {
        database.close();
        resolve(request.result);
      };
      transaction.onabort = () => {
        database.close();
        reject(transaction.error);
      };
    };
  });
}

async function loadPairing() {
  // Version 1 kept a key in local storage and sent it with every request.
  await chrome.storage.local.remove("clientKey");
  return (await pairingStore("readonly", (store) => store.get("current"))) ?? null;
}

async function forgetPairing() {
  pairing = null;
  await pairingStore("readwrite", (store) => store.delete("current"));
}

/// ECDH with NextPass's key, then HKDF-SHA256 salted with both public keys.
/// The result is an HMAC key that cannot be exported.
async function deriveSecret(privateKey, clientPublicRaw, serverPublicRaw) {
  const serverKey = await crypto.subtle.importKey("raw", serverPublicRaw, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const shared = await crypto.subtle.deriveBits({ name: "ECDH", public: serverKey }, privateKey, 256);
  const hkdfKey = await crypto.subtle.importKey("raw", shared, "HKDF", false, ["deriveKey"]);
  const salt = new Uint8Array(clientPublicRaw.byteLength + serverPublicRaw.byteLength);
  salt.set(new Uint8Array(clientPublicRaw), 0);
  salt.set(new Uint8Array(serverPublicRaw), clientPublicRaw.byteLength);
  return crypto.subtle.deriveKey(
    { name: "HKDF", hash: "SHA-256", salt, info: encoder.encode(HKDF_INFO) },
    hkdfKey,
    { name: "HMAC", hash: "SHA-256", length: 256 },
    false,
    ["sign", "verify"],
  );
}

/// The 6-digit code NextPass shows in its approval dialog, derived from the
/// shared secret: it only matches if both ends computed the same secret.
async function pairingCode(key) {
  const tag = new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode("nextpass-pairing-code")));
  const value = ((tag[0] << 24) >>> 0) + (tag[1] << 16) + (tag[2] << 8) + tag[3];
  return String(value % 1000000).padStart(6, "0");
}

/// What NextPass lists this browser as, e.g. "Brave (Chromium 140)" or
/// "Google Chrome 140".
function browserName() {
  const brands = navigator.userAgentData?.brands ?? [];
  const chromium = brands.find((entry) => entry.brand === "Chromium");
  const own = brands.find((entry) => entry.brand !== "Chromium" && !/not.?a.?brand/i.test(entry.brand));
  if (navigator.brave) return chromium ? `Brave (Chromium ${chromium.version})` : "Brave";
  if (own) return `${own.brand} ${own.version}`;
  return chromium ? `Chromium ${chromium.version}` : "Chromium";
}

/// The first four hex digits of the key's SHA-256, as NextPass shows them
/// beside this browser in Settings.
function connectionID() {
  return pairing ? pairing.clientId.slice(0, 4).toUpperCase() : "";
}

function element(tag, props = {}, children = []) {
  const node = document.createElement(tag);
  Object.assign(node, props);
  for (const child of children) node.append(child);
  return node;
}

function showMessage(text, { warn = false, button, onClick } = {}) {
  content.replaceChildren(element("div", { className: warn ? "message warn" : "message", textContent: text }));
  if (button) {
    const action = element("button", { className: "primary", textContent: button });
    action.addEventListener("click", onClick);
    content.append(action);
  }
}

async function refresh() {
  let status;
  try {
    status = pairing ? await send({ action: "status" }) : { ok: true, paired: false };
    if (status.error === "unpaired") status = { ok: true, paired: false };
  } catch {
    showMessage("Open NextPass on this Mac, then try again.", { warn: true, button: "Try Again", onClick: refresh });
    return;
  }
  if (!status.ok) {
    showMessage(`NextPass reported an error: ${status.error}`, { warn: true });
    return;
  }
  if (!status.paired) {
    showMessage("Allow this browser to use NextPass. NextPass will ask you to confirm.", {
      button: "Connect to NextPass",
      onClick: pair,
    });
    return;
  }
  if (status.database) databaseLabel.textContent = status.database;
  footer.textContent = `Connection ID ${connectionID()} · ${browserName()}`;
  if (!status.unlocked) {
    showMessage("NextPass is locked.", { button: "Unlock in NextPass", onClick: unlock });
    return;
  }
  showSearch();
}

// Pairing: exchange public keys, derive the shared secret, show the code
// derived from it. NextPass shows the same code in its dialog only if it
// derived the same secret; its signed answer proves the app is NextPass.
async function pair() {
  let keys;
  let serverPublicRaw;
  let start;
  try {
    keys = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, false, ["deriveBits"]);
    const clientPublicRaw = await crypto.subtle.exportKey("raw", keys.publicKey);
    start = await post({ action: "pairStart", clientName: browserName(), clientPublicKey: toBase64(clientPublicRaw) });
    if (!start.ok) return showPairingFailure(start);
    serverPublicRaw = fromBase64(start.serverPublicKey);
    const secret = await deriveSecret(keys.privateKey, clientPublicRaw, serverPublicRaw);
    const clientId = hex(await crypto.subtle.digest("SHA-256", clientPublicRaw));
    if (clientId !== start.clientId) return showPairingFailure({ error: "badSignature" });
    const code = await pairingCode(secret);
    showMessage("In NextPass, allow this browser only if it shows this code:");
    content.append(element("div", { className: "code", textContent: `${code.slice(0, 3)} ${code.slice(3)}` }));

    const confirmNonce = nonce();
    const response = await post({
      action: "pairConfirm",
      clientId,
      nonce: confirmNonce,
      proof: await hmac(secret, "confirm", `${clientId}|${confirmNonce}`),
    });
    if (typeof response.payload !== "string"
        || !(await hmacValid(secret, `res|${confirmNonce}`, response.payload, response.mac))) {
      return showPairingFailure(response);
    }
    pairing = { clientId, secret };
    await pairingStore("readwrite", (store) => store.put(pairing, "current"));
    refresh();
  } catch {
    showPairingFailure(null);
  }
}

function showPairingFailure(response) {
  if (response?.error === "busy") {
    showMessage("NextPass is already asking about a browser. Answer that first.", { warn: true, button: "Try Again", onClick: pair });
  } else if (response?.error === "tooManyAttempts") {
    showMessage("Too many connection attempts. Try again in a few minutes.", { warn: true });
  } else if (response?.error === "upgradeRequired") {
    showMessage("This extension and NextPass don't match. Update both.", { warn: true });
  } else if (!response) {
    showMessage("Open NextPass on this Mac, then try again.", { warn: true, button: "Try Again", onClick: pair });
  } else {
    showMessage("NextPass didn't allow this browser.", { warn: true, button: "Try Again", onClick: pair });
  }
}

async function unlock() {
  if (await unlockAndWait()) showSearch();
}

/// Asks NextPass to come forward and waits until the user has unlocked it.
async function unlockAndWait() {
  await send({ action: "unlock" }).catch(() => null);
  showMessage("Unlock NextPass with Touch ID or your password…");
  for (let attempt = 0; attempt < 120; attempt++) {
    await new Promise((resolve) => setTimeout(resolve, 1000));
    const status = await send({ action: "status" }).catch(() => null);
    if (status?.unlocked) return true;
  }
  showMessage("NextPass is still locked.", { button: "Unlock in NextPass", onClick: unlock });
  return false;
}

/// Explains a refused request; a lock gets an unlock button that resumes `retry`.
function showRequestFailure(response, retry) {
  if (response?.error === "locked") {
    showMessage("NextPass locked itself.", {
      button: "Unlock and Continue",
      onClick: async () => {
        if (await unlockAndWait()) retry();
      },
    });
  } else if (response?.error === "notFound") {
    showMessage("This entry is no longer in your NextPass database.", { warn: true });
  } else if (response?.error === "unpaired") {
    refresh();
  } else if (!response) {
    showMessage("Open NextPass on this Mac, then try again.", { warn: true, button: "Try Again", onClick: retry });
  } else {
    showMessage(`NextPass couldn't provide this entry (${response.error}).`, { warn: true });
  }
}

function showSearch() {
  const field = element("input", { type: "search", placeholder: "Search NextPass", autofocus: true });
  const heading = element("div", { className: "section" });
  const list = element("ul");
  content.replaceChildren(field, heading, list);
  field.focus();

  let debounce;
  const run = async () => {
    const query = field.value.trim();
    const site = currentSite();
    const response = await send({ action: "search", query, url: activeTab?.url ?? "" }).catch(() => null);
    if (site !== currentSite() || !field.isConnected) return;
    if (!response?.ok) {
      if (response?.error === "locked") refresh();
      return;
    }
    entries = response.entries;
    entriesSite = site;
    selectedIndex = 0;
    heading.textContent = query ? "Results" : "For this site";
    renderEntries(list, query);
  };
  field.addEventListener("input", () => {
    clearTimeout(debounce);
    debounce = setTimeout(run, 150);
  });
  field.addEventListener("keydown", (event) => {
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      const step = event.key === "ArrowDown" ? 1 : -1;
      selectedIndex = Math.max(0, Math.min(entries.length - 1, selectedIndex + step));
      renderEntries(list, field.value.trim());
    } else if (event.key === "Enter" && entries[selectedIndex]) {
      fill(entries[selectedIndex], entriesSite);
    }
  });
  run();
}

function renderEntries(list, query) {
  if (entries.length === 0) {
    list.replaceChildren(
      element("li", {
        className: "empty",
        textContent: query ? "No matching entries." : "No entries for this site. Type to search.",
      })
    );
    return;
  }
  list.replaceChildren(
    ...entries.map((entry, index) => {
      const copyUser = element("button", { textContent: "User", title: "Copy username" });
      copyUser.addEventListener("click", async (event) => {
        event.stopPropagation();
        await navigator.clipboard.writeText(entry.username);
        copyUser.textContent = "Copied";
      });
      // NextPass copies the password itself: concealed from clipboard managers
      // and cleared again, and it never passes through the browser.
      const copyPassword = element("button", { textContent: "Password", title: "Copy password" });
      const copy = async () => {
        const response = await send({ action: "copyPassword", entryId: entry.id }).catch(() => null);
        if (response?.ok) {
          copyPassword.textContent = "Copied";
        } else {
          showRequestFailure(response, () => showSearch());
        }
      };
      copyPassword.addEventListener("click", (event) => {
        event.stopPropagation();
        copy();
      });
      const row = element("li", { className: index === selectedIndex ? "selected" : "" }, [
        element("div", { className: "entry" }, [
          element("div", { className: "title", textContent: entry.title || "Untitled" }),
          element("div", { className: "user", textContent: entry.username }),
        ]),
        ...(entry.username ? [copyUser] : []),
        copyPassword,
      ]);
      row.addEventListener("click", () => fill(entry, entriesSite));
      return row;
    })
  );
}

function currentSite() {
  return siteOf(hostOf(activeTab?.url ?? ""));
}

/// The picker window outlives the page it was opened for, so every step of a
/// fill asks the browser where the tab is now. False unless it is still on the
/// site the entry was listed for; the list then starts over for the new site.
async function stillOn(expectedSite) {
  const current = activeTab?.id ? await chrome.tabs.get(activeTab.id).catch(() => null) : null;
  if (!current) {
    window.close();
    return false;
  }
  activeTab = current;
  if (currentSite() === expectedSite) return true;
  pageChanged();
  return false;
}

function pageChanged() {
  entries = [];
  entriesSite = undefined;
  content.replaceChildren();
  refresh();
}

async function fill(entry, expectedSite) {
  if (!(await stillOn(expectedSite))) return;
  const response = await send({ action: "credentials", entryId: entry.id }).catch(() => null);
  if (!response?.ok) {
    showRequestFailure(response, () => fill(entry, expectedSite));
    return;
  }
  if (!(await stillOn(expectedSite))) return;
  const pageSite = expectedSite;
  const allowedSites = [pageSite, ...(await grantedSites(pageSite))];
  if (await fillFrames(response, allowedSites)) {
    window.close();
    return;
  }

  // Some sites load the login form from another site in a frame (ID Austria
  // from service.a-trust.at). Filling there takes the user's explicit consent.
  if (!(await stillOn(expectedSite))) return;
  const otherSites = skippedSites();
  if (otherSites.length === 0) {
    showMessage(fillError ? `NextPass couldn't reach this page: ${fillError}` : `No login fields found on this page. ${describeFrames()}`, { warn: true });
    return;
  }
  const site = otherSites[0];
  showMessage(`The login form on this page comes from ${site}. Fill it there?`, {
    button: `Fill on ${site}`,
    onClick: async () => {
      if (!(await stillOn(expectedSite))) return;
      await rememberGrant(pageSite, site);
      if (await fillFrames(response, [...allowedSites, site])) {
        window.close();
      } else {
        showMessage(`No login fields found on this page. ${describeFrames()}`, { warn: true });
      }
    },
  });
}

/// Fills frame by frame, from the browser's own list of the tab's frames and
/// their current addresses: an iframe's `src` goes stale after a redirect (ID
/// Austria's login frame lands on service.a-trust.at), and one off-limits frame
/// would make an all-frames injection fail outright.
async function fillFrames(credentials, allowedSites) {
  frameReports = [];
  fillError = undefined;
  let lastError;
  for (const frame of await tabFrames()) {
    const host = hostOf(frame.url);
    // A frame without a host of its own (about:blank) is judged inside by the
    // origin it inherited.
    if (host && !isOnSite(host, allowedSites)) {
      frameReports.push({ host, site: siteOf(host), skipped: true });
      continue;
    }
    try {
      const [result] = await chrome.scripting.executeScript({
        target: { tabId: activeTab.id, frameIds: [frame.frameId] },
        func: fillLogin,
        args: [credentials.username, credentials.password, allowedSites],
      });
      if (result?.result) frameReports.push(result.result);
    } catch (error) {
      lastError = error;
    }
  }
  if (frameReports.some((report) => report.filled > 0)) return true;
  if (!frameReports.some((report) => !report.skipped)) fillError = lastError?.message;
  return false;
}

async function tabFrames() {
  return (await chrome.webNavigation.getAllFrames({ tabId: activeTab.id }).catch(() => null))
    ?? [{ frameId: 0, url: activeTab.url }];
}

function hostOf(url) {
  try {
    const parsed = new URL(url);
    return parsed.protocol === "https:" || parsed.protocol === "http:" ? parsed.hostname : "";
  } catch {
    return "";
  }
}

/// A host's registrable domain (apple.com for idmsa.apple.com), from the
/// Public Suffix List; an IP address or single-label host stands for itself.
function siteOf(host) {
  return tldts.getDomain(host, { allowPrivateDomains: true }) ?? host;
}

function isOnSite(host, sites) {
  return sites.some((site) => host === site || host.endsWith(`.${site}`));
}

/// Other sites the user allowed NextPass to fill in on this page's site. An
/// allowance stays with the site it was given on: allowing A-Trust on ID
/// Austria does not let an A-Trust frame on another site get filled.
async function grantedSites(pageSite) {
  const { siteGrants = {} } = await chrome.storage.local.get("siteGrants");
  return siteGrants[pageSite] ?? [];
}

async function rememberGrant(pageSite, frameSite) {
  const { siteGrants = {} } = await chrome.storage.local.get("siteGrants");
  siteGrants[pageSite] = [...new Set([...(siteGrants[pageSite] ?? []), frameSite])];
  await chrome.storage.local.set({ siteGrants });
}

/// Sites whose frames the last fill had to skip: where a login form may be.
function skippedSites() {
  return [...new Set(frameReports.filter((report) => report.skipped).map((report) => report.site))];
}

function describeFrames() {
  if (frameReports.length === 0) return "(No frame answered.)";
  const parts = frameReports.map((report) => report.skipped
    ? `${report.host}: skipped`
    : `${report.host}: ${report.inputs} fields, ${report.passwords} password`);
  return `(${parts.join("; ")})`;
}

// Runs inside the page (each frame). Fills only frames on an allowed site —
// the page's own, plus sites the user allowed — so a login box embedded from
// anywhere else never receives the password.
function fillLogin(username, password, allowedSites) {
  // The origin, not the URL: an about:blank or srcdoc frame a page writes its
  // login form into has no host of its own but inherits the page's origin.
  const frameHost = location.origin === "null" ? "" : new URL(location.origin).hostname;
  const report = { host: frameHost || location.href.slice(0, 40), inputs: 0, passwords: 0, filled: 0 };
  const allowed = frameHost !== "" && allowedSites.some((site) => frameHost === site || frameHost.endsWith(`.${site}`));
  if (!allowed) return { ...report, skipped: true };

  const isUsable = (input) => {
    const rect = input.getBoundingClientRect();
    const style = getComputedStyle(input);
    return rect.width > 0 && rect.height > 0 && style.visibility !== "hidden"
      && style.display !== "none" && !input.disabled && !input.readOnly;
  };
  const setValue = (input, value) => {
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set;
    input.focus();
    setter.call(input, value);
    input.dispatchEvent(new Event("input", { bubbles: true }));
    input.dispatchEvent(new Event("change", { bubbles: true }));
  };

  const inputs = [...document.querySelectorAll("input")].filter(isUsable);
  report.inputs = inputs.length;
  report.passwords = inputs.filter((input) => input.type === "password").length;
  const isUserField = (input) => ["text", "email", "tel", ""].includes(input.type) || input.autocomplete === "username";
  const passwordField = inputs.find((input) => input.type === "password");
  let userField;
  if (passwordField) {
    const before = inputs.slice(0, inputs.indexOf(passwordField)).reverse();
    userField = before.find(isUserField);
  } else {
    // A two-step login asks for the user name alone first.
    const candidates = inputs.filter(isUserField);
    userField = candidates.find((input) => /user|mail|login|name/i.test(`${input.name} ${input.id} ${input.autocomplete}`)) ?? candidates[0];
  }

  if (passwordField && password) {
    setValue(passwordField, password);
    report.filled++;
  }
  if (userField && username) {
    setValue(userField, username);
    report.filled++;
  }
  return report;
}

(async () => {
  pairing = await loadPairing();
  // Opened in a window of its own (background.js), the address names the tab.
  const tabId = Number(new URLSearchParams(location.search).get("tabId"));
  if (tabId) {
    document.documentElement.classList.add("window");
    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape") window.close();
    });
    activeTab = await chrome.tabs.get(tabId).catch(() => undefined);
    chrome.tabs.onRemoved.addListener((id) => {
      if (id === tabId) window.close();
    });
    chrome.tabs.onUpdated.addListener((id, change, tab) => {
      if (id !== tabId || !change.url) return;
      const site = currentSite();
      activeTab = tab;
      if (currentSite() !== site) pageChanged();
    });
  } else {
    [activeTab] = await chrome.tabs.query({ active: true, currentWindow: true });
  }
  refresh();
})();
