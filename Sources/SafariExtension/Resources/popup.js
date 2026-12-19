// The popover: shows the current page as mull would log it, a compact reflection pane,
// and Save. Nothing is written to the journal until Save; what's typed is kept as a draft in the
// extension's storage (per page), so clicking away loses nothing. All journal logic lives in
// Swift (JournalCore's SafariBridge), down to each field's placeholder and whether its × takes
// a hold; this file only renders what it's sent and sends back what was typed.

const api = globalThis.browser;
// The language chosen in mull's Settings, once the app has said it (`lang` in its replies).
// Safari's i18n only follows the Mac's language, so that language's messages are read from the
// extension's own _locales; without a choice ("System"), Safari's messages. The last language
// the app said is kept, so what shows before or instead of its reply speaks it too.
let chosen = null;
const LANG_KEY = "lang";
const t = (key, ...subs) => (chosen ? fill(chosen[key], subs) : api.i18n.getMessage(key, subs)) || key;
// A message filled in as Safari's getMessage does (WebKit's WebExtensionLocalization): each
// $NAME$ placeholder not after a "$" becomes its content, then each $1-$9 not after a "$" its
// substitution, then "$$" becomes "$".
function fill(entry, subs) {
  if (!entry?.message) return "";
  const named = {};
  for (const [name, p] of Object.entries(entry.placeholders ?? {})) named[name.toLowerCase()] = p?.content ?? "";
  let text = replaceEach(entry.message, /(?:[^$]|^)(\$([A-Za-z0-9_@]+)\$)/g, (name) => named[name.toLowerCase()] ?? "");
  text = replaceEach(text, /(?:[^$]|^)(\$([0-9]))/g, (n) => (n > 0 && n <= subs.length ? subs[n - 1] : ""));
  return text.split("$$").join("$");
}
// WebKit's loop: find the next placeholder from where it got to, replace every copy of it, and
// go on from there, so a placeholder right after a replaced one counts too.
function replaceEach(text, pattern, value) {
  let index = 0;
  while (index < text.length) {
    pattern.lastIndex = index;
    const match = pattern.exec(text);
    if (!match) break;
    const replacement = value(match[2]);
    text = text.split(match[1]).join(replacement);
    index = match.index + Math.max(0, replacement.length - 1);
  }
  return text;
}
// Speaks `lang` (null: the Mac's language, Safari's messages). The popover's language is the
// one its messages came from (screen readers, hyphenation).
async function speak(lang) {
  chosen = null;
  if (lang) {
    try {
      chosen = await (await fetch(api.runtime.getURL(`_locales/${lang}/messages.json`))).json();
    } catch {}
  }
  document.documentElement.lang = t("lang_code");
}
// Every reply of the app says its language: kept for next time, or forgotten for "System".
async function heard(lang) {
  if (lang) await api.storage.local.set({ [LANG_KEY]: lang });
  else await api.storage.local.remove(LANG_KEY);
  await speak(lang);
}
const HOLD_MS = 700; // RemovalRule.holdDuration in the app

// `base` identifies the entry's saved reflection a draft starts from (null for a new page).
// `types`, `typeEditable` and `showsPlace` are how the app says to show the page's type.
const state = {
  url: null, title: null, page: null, item: null, reflection: null, base: null, dirty: false,
  types: [], typeEditable: false, showsPlace: false,
};

const native = (message) => api.runtime.sendNativeMessage("application.id", message);
const draftKey = () => "draft:" + state.url.split("#")[0];

async function start() {
  const status = document.getElementById("status");
  await speak((await api.storage.local.get(LANG_KEY))[LANG_KEY]);
  status.textContent = t("loading");
  const [tab] = await api.tabs.query({ active: true, currentWindow: true });
  if (!tab?.url || !/^https?:/.test(tab.url)) { status.textContent = t("no_page"); return; }
  state.url = tab.url;
  state.title = tab.title;
  // The app decides whether a kept draft is still good, and the type it brings back.
  const stored = (await api.storage.local.get(draftKey()))[draftKey()];
  const draft = stored ? { mediaType: stored.mediaType, base: stored.base ?? null } : undefined;
  let reply;
  try {
    reply = await native({ action: "page", url: state.url, title: state.title, draft });
  } catch {
    status.textContent = t("unreachable");
    return;
  }
  if (reply) await heard(reply.lang);
  if (!reply || reply.error) { status.textContent = t("no_page"); return; }
  state.page = reply.page;
  state.item = reply.item ?? null;
  state.reflection = reply.reflection;
  state.base = reply.base ?? null;
  state.types = reply.types ?? [];
  state.typeEditable = reply.typeEditable ?? false;
  state.showsPlace = reply.showsPlace ?? false;
  if (stored && !reply.keepsDraft) {
    await api.storage.local.remove(draftKey());
  } else if (stored?.reflection) {
    state.reflection = stored.reflection;
    state.dirty = true;
    await reshow();
  }
  render();
}

// MARK: Rendering

function el(tag, props = {}, ...children) {
  const node = Object.assign(document.createElement(tag), props);
  for (const child of children) if (child != null) node.append(child);
  return node;
}

function render() {
  const app = document.getElementById("app");
  const focusedID = document.activeElement?.dataset?.id;
  app.replaceChildren(header(), stars(), ...groups(), footer());
  autosize();
  if (focusedID) app.querySelector(`[data-id="${focusedID}"]`)?.focus();
}

function header() {
  const { page, item } = state;
  const cover = page.coverURL
    ? el("img", { className: "cover", src: page.coverURL, alt: "" })
    : el("div", { className: "cover", style: `background: var(--${page.mediaType})` });
  const known = item
    ? el("div", { className: "known", textContent: t("already_logged", new Date(item.loggedAt).toLocaleDateString(document.documentElement.lang)) })
    : null;
  // A series episode: which one, editable; the name follows from TVmaze when saved.
  const title = state.placeChanged ? `S${page.season} · E${page.episode}` : page.title;
  return el("div", {},
    el("div", { className: "header" }, cover,
      el("div", {},
        el("div", { className: "meta" }, state.typeEditable ? typeMenu() : t("type_" + page.mediaType),
          page.creator ? " · " + page.creator : null),
        el("div", { className: "title", textContent: title }),
        state.showsPlace ? place() : null)),
    known);
}

// The types the app offers, when it says the type can be changed.
function typeMenu() {
  const menu = el("select", { className: "type", ariaLabel: t("type"), onchange: (e) => chooseType(e.target.value) },
    ...state.types.map((type) => el("option", { value: type, textContent: t("type_" + type) })));
  menu.value = state.page.mediaType;
  menu.dataset.id = "type";  // keeps the focus across re-renders
  return menu;
}

// The app sends the page as the new type and that type's fields with what was typed carried
// over; the menu goes back to the current type when it can't be reached. What's typed while
// waiting is sent again, so the reply carries it over too; a later pick wins.
let typeTurn = 0;
const typed = () => JSON.stringify([state.page, state.reflection]);
async function chooseType(type) {
  const turn = ++typeTurn;
  let reply = null;
  let sent;
  do {
    sent = typed();
    try {
      reply = await native({ action: "template", mediaType: type, page: state.page, reflection: state.reflection });
    } catch {
      reply = null;
    }
    if (turn !== typeTurn) return;
  } while (reply?.page && !reply.error && typed() !== sent);
  if (!reply?.page || reply.error) { render(); return; }
  change(() => {
    state.page = reply.page;
    state.reflection = reply.reflection;
    state.showsPlace = reply.showsPlace ?? false;
  });
}

function place() {
  const number = (key, label) => el("label", { className: "place-field" },
    el("span", { textContent: label }),
    el("input", {
      type: "number", min: "1", value: String(state.page[key]), ariaLabel: t(key),
      onchange: (e) => {
        const value = parseInt(e.target.value, 10);
        if (value > 0) change(() => { state.page[key] = value; state.placeChanged = true; });
      },
    }));
  return el("div", { className: "place" }, number("season", "S"), number("episode", "E"));
}

function stars() {
  const row = el("div", { className: "stars", role: "radiogroup", ariaLabel: t("rating") });
  for (let n = 1; n <= 5; n++) {
    const on = (state.reflection.rating ?? 0) >= n;
    row.append(el("button", {
      className: on ? "on" : "", textContent: "★", ariaLabel: t("stars", String(n)),
      onclick: () => change(() => { state.reflection.rating = state.reflection.rating === n ? null : n; }),
    }));
  }
  return row;
}

// Takeaways under one heading, then each connection and own question under its prompt.
function groups() {
  const fields = state.reflection.fields;
  const takeaways = fields.filter((f) => f.kind === "takeaway");
  const out = [];
  if (takeaways.length) {
    out.push(el("div", { className: "group" },
      el("div", { className: "heading", textContent: takeaways[0].prompt || t("takeaways") }),
      ...takeaways.map(fieldRow),
      el("button", { className: "add", textContent: t("add_takeaway"), onclick: () => add("takeaway") })));
  } else {
    out.push(el("button", { className: "add", textContent: t("add_takeaway"), onclick: () => add("takeaway") }));
  }
  for (const field of fields.filter((f) => f.kind !== "takeaway")) {
    const heading = field.kind === "connection" || field.kind === "review"
      ? el("div", { className: "heading", textContent: field.prompt || t(field.kind) })
      : el("div", { className: "heading" }, el("input", {
          value: field.prompt ?? "", placeholder: t("your_question"),
          oninput: (e) => change(() => { field.prompt = e.target.value; }, false),
        }));
    out.push(el("div", { className: "group" }, heading, fieldRow(field)));
  }
  out.push(el("button", { className: "add", textContent: t("ask_yourself"), onclick: () => add("custom") }));
  return out;
}

// The grey text inside a field, as the app sent it: a message key and its substitutions.
function placeholder(field) {
  const text = field.placeholder;
  return text ? t(text.key, ...(text.args ?? [])) : "";
}

function fieldRow(field) {
  const area = el("textarea", {
    rows: 1, value: field.answer ?? "", placeholder: placeholder(field),
    oninput: (e) => { autosize(e.target); change(() => { field.answer = e.target.value; }, false); },
  });
  area.dataset.id = field.id;
  return el("div", { className: "field" }, area, removeButton(field));
}

// MARK: The × (one click, or a 0.7 s hold when the app says the field has content)

// `field.hold` is read at each press: typing can change it without a re-render.
function removeButton(field) {
  const button = el("button", { className: "remove", textContent: "×", ariaLabel: t("remove") });
  button.dataset.remove = field.id;
  button.title = field.hold ? t("hold_to_remove") : "";
  const remove = async () => {
    state.reflection.fields = state.reflection.fields.filter((f) => f.id !== field.id);
    await reshow();  // the takeaways after it are numbered again
    change(() => {});
  };
  let timer = null;
  const cancel = () => { clearTimeout(timer); timer = null; button.classList.remove("holding"); };
  button.onclick = () => { if (!field.hold) remove(); };
  button.onpointerdown = () => {
    if (!field.hold) return;
    button.classList.add("holding");
    timer = setTimeout(() => { cancel(); remove(); }, HOLD_MS);
  };
  button.onpointerup = cancel;
  button.onpointerleave = cancel;
  // Keyboard and VoiceOver: confirm instead of holding.
  button.onkeydown = (e) => {
    if (field.hold && (e.key === "Enter" || e.key === " ")) {
      e.preventDefault();
      if (confirm(t("remove") + "?")) remove();
    }
  };
  return button;
}

// The app adds the field where it belongs.
async function add(kind) {
  const reply = await reshow(kind);
  if (!reply?.added) return;
  change(() => {});
  document.querySelector(`[data-id="${reply.added}"]`)?.focus();
}

// Sends the reflection as typed and takes it back as the app shows it (placeholders, which ×
// takes a hold), after adding a field of `kind` if asked. Null when the app can't be reached.
async function reshow(kind) {
  try {
    const reply = await native({ action: "show", reflection: state.reflection, add: kind });
    if (!reply || reply.error) return null;
    state.reflection = reply.reflection;
    return reply;
  } catch {
    return null;
  }
}

// After typing: only which × takes a hold can change. Updated in place, so the field being
// typed in keeps its cursor.
async function refreshHolds() {
  const sent = state.reflection;
  try {
    const reply = await native({ action: "show", reflection: sent });
    if (!reply || reply.error || state.reflection !== sent) return;
    for (const shown of reply.reflection.fields) {
      const field = sent.fields.find((f) => f.id === shown.id);
      if (!field) continue;
      field.hold = shown.hold;
      const button = document.querySelector(`[data-remove="${shown.id}"]`);
      if (button) button.title = shown.hold ? t("hold_to_remove") : "";
    }
  } catch {}
}

function autosize(area) {
  const areas = area ? [area] : document.querySelectorAll("textarea");
  for (const a of areas) { a.style.height = "auto"; a.style.height = a.scrollHeight + "px"; }
}

// MARK: Drafts and saving

let draftTimer = null;
let holdTimer = null;
function change(mutate, rerender = true) {
  mutate();
  state.dirty = true;
  clearTimeout(draftTimer);
  draftTimer = setTimeout(() => api.storage.local.set({ [draftKey()]: { reflection: state.reflection, mediaType: state.page.mediaType, base: state.base, at: Date.now() } }), 250);
  if (!rerender) { clearTimeout(holdTimer); holdTimer = setTimeout(refreshHolds, 250); }
  if (rerender) render(); else updateFooter();
}

function footer() {
  return el("div", { className: "footer" },
    el("span", { className: "note", id: "note", textContent: state.dirty ? t("draft_kept") : "" }),
    state.item ? el("button", { className: "open", textContent: t("open_in_app"), onclick: openInApp }) : null,
    el("button", { className: "save", id: "save", textContent: t("save"), disabled: !state.dirty, onclick: save }));
}

function updateFooter() {
  document.getElementById("note").textContent = state.dirty ? t("draft_kept") : "";
  document.getElementById("save").disabled = !state.dirty;
}

async function save() {
  const note = document.getElementById("note");
  try {
    const reply = await native({
      action: "save", url: state.url, title: state.title, page: state.page,
      itemID: state.item?.id, reflection: state.reflection,
    });
    if (!reply || reply.error) throw new Error(reply?.error);
    clearTimeout(draftTimer);
    await api.storage.local.remove(draftKey());
    state.item = reply.item ?? state.item;
    state.base = reply.base ?? state.base;
    state.typeEditable = reply.typeEditable ?? false;
    state.showsPlace = reply.showsPlace ?? false;
    state.dirty = false;
    render();
    document.getElementById("note").textContent = t("saved");
  } catch {
    note.textContent = t("save_failed");
  }
}

// Long reflections continue in the app: save what's here first, then open the entry's pane.
async function openInApp() {
  if (state.dirty) await save();
  if (!state.item || state.dirty) return;
  await native({ action: "open", itemID: state.item.id });
  window.close();
}

start();
