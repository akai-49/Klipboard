import { isWebPage } from "./note.js";
import { browserNotes, deleteNote, moveNotesToApp } from "./store.js";

const listEl = document.getElementById("notes");
const searchEl = document.getElementById("search");
const statusEl = document.getElementById("status");

function element(tag, className, text) {
  const el = document.createElement(tag);
  el.className = className;
  el.textContent = text;
  return el;
}

function button(label, onClick) {
  const el = element("button", "link-btn", label);
  el.type = "button";
  el.addEventListener("click", () => onClick(el));
  return el;
}

function noteItem(note) {
  const li = element("li", "earlier-item", "");
  if (note.text) li.append(element("div", "earlier-quote", note.text));
  if (note.note) li.append(element("div", "earlier-note", note.note));

  const row = element("div", "actions", "");
  const page = element("a", "host", note.title || note.url);
  if (isWebPage(note.url)) page.href = note.url;
  page.title = note.url;
  const copy = button("Copy", async (el) => {
    await navigator.clipboard.writeText([note.text, note.note, note.url].filter(Boolean).join("\n\n"));
    el.textContent = "Copied";
    setTimeout(() => { el.textContent = "Copy"; }, 1500);
  });
  const remove = button("Delete", async () => {
    if (!confirm("Delete this note?")) return;
    await deleteNote(note.id);
    await render();
  });
  row.append(page, element("span", "earlier-date", new Date(note.savedAt).toLocaleDateString()), copy, remove);
  li.append(row);
  return li;
}

async function render() {
  const query = searchEl.value.trim().toLowerCase();
  const all = await browserNotes();
  const shown = all.filter((n) =>
    [n.text, n.note, n.title, n.url].some((part) => part?.toLowerCase().includes(query))
  );
  listEl.replaceChildren(...shown.map(noteItem));
  statusEl.hidden = shown.length > 0;
  statusEl.textContent = all.length ? "No notes match." : "No notes in this browser.";
}

searchEl.addEventListener("input", render);
chrome.storage.local.onChanged.addListener(render);
await moveNotesToApp();
await render();
