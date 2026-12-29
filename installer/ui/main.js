{
const { invoke } = window.__TAURI__.core;
const { listen } = window.__TAURI__.event;
const $ = (id) => document.getElementById(id);

const state = { settings: {}, phones: [], apps: {}, chosen: null, latest: null, busy: false, usb: true };
let t = TEXT.en;

const when = (seconds) => new Date(seconds * 1000).toLocaleString(state.settings.language, { day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" });
const phone = () => state.phones.find((p) => p.udid === state.chosen);
/** The AstraGram that lasts longest, when a phone has two. */
const app = (udid) => (state.apps[udid] ?? []).reduce((a, b) => ((b.expires ?? 0) > (a?.expires ?? -1) ? b : a), null);

function element(tag, className, text) {
  const e = document.createElement(tag);
  e.className = className;
  e.textContent = text;
  return e;
}

function drawPhones() {
  const list = $("phones");
  list.replaceChildren(...state.phones.map((p) => {
    const button = element("button", "phone", "");
    button.setAttribute("aria-pressed", p.udid === state.chosen);
    button.disabled = state.busy;
    const words = document.createElement("span");
    const about = element("span", "", `iOS ${p.version}, ${p.wifi ? t.byWifi : t.byCable}`);
    words.append(element("b", "", p.name), about);
    if (state.apps[p.udid]) {
      const installed = app(p.udid);
      const late = installed && (installed.expires ?? 0) * 1000 < Date.now();
      const text = !installed ? t.notInstalled : late ? t.ended : t.until(when(installed.expires));
      words.append(document.createElement("br"), element("span", late ? "late" : "", text));
    }
    button.append(words);
    button.onclick = () => { state.chosen = p.udid; draw(); };
    return button;
  }));
  if (!state.phones.length) list.append(element("p", "", state.usb ? t.connect : t.errors.usbmuxd));
}

function draw() {
  document.documentElement.lang = state.settings.language;
  for (const e of document.querySelectorAll("[data-t]")) e.textContent = t[e.dataset.t];
  $("language").value = state.settings.language;
  $("privacy").replaceChildren(...t.privacy.flatMap(([title, text]) => [element("h3", "", title), element("p", "", text)]));
  $("erase").disabled = state.busy;
  $("release").textContent = state.latest?.title.replace(/^AstraGram /, "") ?? "";
  const email = state.settings.email;
  $("signed-in").hidden = !email;
  $("sign-in").hidden = !!email;
  $("email-shown").textContent = email ?? "";
  for (const id of ["sign-out", "sign-in-button", "email", "password", "auto-renew"]) $(id).disabled = state.busy;
  drawPhones();
  const installed = phone() && app(phone().udid);
  $("install").textContent = installed ? t.update : t.install;
  $("install").hidden = !email;
  $("install").disabled = state.busy || !phone();
  $("renew").hidden = !email || !installed;
  $("renew").disabled = state.busy;
  // With the newest build there already, the likely wish is to renew.
  const newest = !!installed && installed.build >= (state.latest?.build ?? Infinity);
  $("install").className = newest ? "secondary" : "primary";
  $("renew").className = newest ? "primary" : "secondary";
}

function showStep(name, percent) {
  $("progress").hidden = false;
  $("step").textContent = t.steps[name] + (percent == null ? "" : `, ${percent}%`);
  $("bar").parentElement.classList.toggle("waiting", percent == null);
  $("bar").style.width = percent == null ? "" : `${percent}%`;
}

function say(text, raw, link) {
  $("message").hidden = false;
  $("message").className = raw == null ? "" : "bad";
  $("message-text").textContent = text;
  $("message-details").hidden = raw == null;
  $("message-raw").textContent = raw ?? "";
  $("message-link").hidden = !link;
  if (link) {
    $("message-link").textContent = t.links[link];
    $("message-link").onclick = () => invoke("open_link", { name: link });
  }
}

const LINKS = { usbmuxd: "itunes", account_locked: "unlock" };
const fail = (e) => say(t.errors[e?.kind] ?? t.errors.other, e?.details ?? String(e), LINKS[e?.kind]);

/** Runs one long action with the buttons off. */
async function work(first, action) {
  if (state.busy) return;
  state.busy = true;
  $("message").hidden = true;
  showStep(first, null);
  draw();
  try {
    await action();
  } catch (e) {
    if (e?.kind === "other_team") $("team-dialog").showModal();
    else if (e?.kind === "confirm_update") await askUpdate();
    else fail(e);
  }
  state.busy = false;
  $("progress").hidden = true;
  state.settings = await invoke("get_settings");
  draw();
}

async function askUpdate() {
  await inspect(state.chosen);
  const now = app(state.chosen)?.build;
  $("update-text").textContent = t.updateText(now ?? "?", state.latest?.build ?? "?");
  $("update-foreign").hidden = state.settings.udid === state.chosen && state.settings.installedBuild === now;
  $("update-dialog").showModal();
}

async function inspect(udid) {
  try {
    state.apps[udid] = await invoke("inspect_phone", { udid });
  } catch {
    // A phone that does not trust this computer yet says nothing. The install asks for that.
    delete state.apps[udid];
  }
  draw();
}

let lastPhones = "";
async function lookForPhones() {
  if (!state.busy) {
    try {
      state.phones = await invoke("list_phones");
      state.usb = true;
    } catch {
      state.phones = [];
      state.usb = false;
    }
    const now = JSON.stringify([state.usb, state.phones]);
    if (now !== lastPhones) {
      lastPhones = now;
      if (!phone()) state.chosen = (state.phones.find((p) => p.udid === state.settings.udid) ?? state.phones[0])?.udid ?? null;
      draw();
      for (const p of state.phones) inspect(p.udid);
    }
  }
  setTimeout(lookForPhones, 3000);
}

const install = (allowSecond, confirmed) => work("trust", async () => {
  const udid = state.chosen;
  await invoke("install_app", { udid, allowSecond, confirmed });
  await inspect(udid);
  say(t.installed);
});

$("install").onclick = () => install(false, false);
$("update-cancel").onclick = () => $("update-dialog").close();
$("update-go").onclick = () => { $("update-dialog").close(); install(false, true); };
$("renew").onclick = () => work("renew", async () => {
  const udid = state.chosen;
  const installed = await invoke("renew_now", { udid });
  await inspect(udid);
  say(t.renewed(when(installed.expires)));
});

$("sign-in").onsubmit = (event) => {
  event.preventDefault();
  const password = $("password").value;
  work("sign_in", async () => {
    await invoke("sign_in", { email: $("email").value, password, autoRenew: $("auto-renew").checked });
    $("password").value = "";
  });
};
$("sign-out").onclick = () => work("sign_in", () => invoke("sign_out"));
$("team-cancel").onclick = () => { $("team-dialog").close(); work("sign_in", () => invoke("sign_out")); };
$("team-second").onclick = () => { $("team-dialog").close(); install(true, true); };

function setLanguage(language) {
  state.settings.language = language;
  t = TEXT[language];
  invoke("set_language", { language });
  draw();
}
$("language").append(...Object.entries(TEXT).map(([language, { name }]) => new Option(name, language)));
$("language").onchange = () => setLanguage($("language").value);

/** The system's first language the program has. Belarusian and Kazakh get Russian, as on the site. */
function systemLanguage() {
  for (const tag of navigator.languages) {
    const language = tag.slice(0, 2).toLowerCase();
    if (TEXT[language]) return language;
    if (language === "be" || language === "kk") return "ru";
  }
  return "en";
}

$("source").onclick = () => invoke("open_link", { name: "code" });
$("app-policy").onclick = () => invoke("open_link", { name: "privacy" });
$("show-privacy").onclick = () => $("privacy-dialog").showModal();
$("privacy-close").onclick = () => $("privacy-dialog").close();
$("erase").onclick = () => { $("privacy-dialog").close(); $("erase-dialog").showModal(); };
$("erase-cancel").onclick = () => $("erase-dialog").close();
$("erase-go").onclick = () => {
  $("erase-dialog").close();
  work("sign_in", async () => {
    await invoke("erase");
    say(t.erased);
  });
};

const read = async (file) => (await fetch(file)).text();
$("show-license").onclick = async () => {
  $("license-dialog").showModal();
  $("license").textContent = await read("license.txt");
};
$("license-close").onclick = () => $("license-dialog").close();
$("third-party").onclick = async () => {
  $("libraries").hidden = !$("libraries").hidden;
  $("libraries").textContent ||= await read("licenses.txt");
};

function answerCode(answer) {
  $("code-dialog").close();
  invoke("answer_code", { answer });
}
$("code-dialog").onsubmit = (event) => {
  event.preventDefault();
  const code = $("code").value.trim();
  if (/^\d{6}$/.test(code)) answerCode({ SubmitCode: code });
};
$("code-cancel").onclick = () => answerCode("Abort");
$("code-dialog").oncancel = (event) => { event.preventDefault(); answerCode("Abort"); };

listen("ask-code", ({ payload }) => {
  const chosen = payload.numbers.find((n) => n.id === payload.selectedNumberId);
  $("code-text").textContent = payload.lastError ?? (payload.sms && chosen ? t.codeSms(chosen.lastTwoDigits) : t.codeText);
  $("numbers").replaceChildren(...payload.numbers.map((n) => {
    const button = element("button", "link", t.codeSend(n.lastTwoDigits));
    button.type = "button";
    button.onclick = () => answerCode({ SendSms: n.id });
    return button;
  }));
  $("code").value = "";
  $("code-dialog").showModal();
  $("code").focus();
});

function answerCertificates(serials) {
  $("certificates-dialog").close();
  invoke("answer_certificates", { serials });
}
$("certificates-cancel").onclick = () => answerCertificates(null);
$("certificates-dialog").oncancel = (event) => { event.preventDefault(); answerCertificates(null); };

listen("ask-certificates", ({ payload }) => {
  $("certificates").replaceChildren(...payload.map((c) => {
    const button = element("button", "secondary", t.revoke(c.machine ?? t.unnamed));
    button.onclick = () => answerCertificates([c.serial]);
    return button;
  }));
  $("certificates-dialog").showModal();
});

listen("step", ({ payload }) => showStep(payload.name, payload.percent));
listen("renew-failed", ({ payload }) => fail(payload));
listen("changed", async () => {
  state.settings = await invoke("get_settings");
  if (state.settings.udid && !state.busy) inspect(state.settings.udid);
});

(async () => {
  state.settings = await invoke("get_settings");
  setLanguage(TEXT[state.settings.language] ? state.settings.language : systemLanguage());
  lookForPhones();
  try {
    state.latest = await invoke("latest_release");
    draw();
  } catch (e) {
    fail(e);
  }
})();
}
