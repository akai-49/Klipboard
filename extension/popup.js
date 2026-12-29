import {
  isWebPage,
  notePayload,
  errorText,
  detectBrowser,
  readSelection,
} from "./note.js";
import { saveNote, listNotes, browserNotes, moveNotesToApp } from "./store.js";

const pageHostEl = document.getElementById("page-host");
const statusEl = document.getElementById("status");
const formEl = document.getElementById("note-form");
const selectionEl = document.getElementById("selection");
const noteInput = document.getElementById("note-input");
const saveBtn = document.getElementById("save-btn");
const earlierSection = document.getElementById("earlier-section");
const earlierList = document.getElementById("earlier-list");
const allNotesBtn = document.getElementById("all-notes");

let currentTab = null;
let selectedText = "";

function showStatus(message, kind = "") {
  statusEl.textContent = message;
  statusEl.className = kind ? `status ${kind}` : "status";
  statusEl.hidden = false;
}

function clearStatus() {
  statusEl.hidden = true;
  statusEl.textContent = "";
}

function draftKey(url) {
  return `draft:${url}`;
}

/** Render earlier notes for this URL using textContent only. */
function renderNotes(notes) {
  earlierList.replaceChildren();
  if (!Array.isArray(notes) || notes.length === 0) {
    earlierSection.hidden = true;
    return;
  }

  for (const item of notes) {
    const li = document.createElement("li");
    li.className = "earlier-item";

    if (item.text) {
      const quote = document.createElement("div");
      quote.className = "earlier-quote";
      quote.textContent = item.text;
      li.appendChild(quote);
    }

    if (item.note) {
      const note = document.createElement("div");
      note.className = "earlier-note";
      note.textContent = item.note;
      li.appendChild(note);
    }

    if (item.date) {
      const date = document.createElement("div");
      date.className = "earlier-date";
      date.textContent = new Date(item.date).toLocaleDateString();
      li.appendChild(date);
    }

    earlierList.appendChild(li);
  }
  earlierSection.hidden = false;
}

async function loadEarlierNotes(url) {
  try {
    const res = await listNotes(url);
    if (res?.ok) {
      renderNotes(res.notes);
    } else if (res?.error) {
      showStatus(errorText(res.error), "error");
    }
  } catch (err) {
    showStatus(errorText(err), "error");
  }
}

async function save() {
  if (!currentTab || saveBtn.disabled) return;
  saveBtn.disabled = true;
  clearStatus();

  try {
    const payload = notePayload({
      text: selectedText,
      note: noteInput.value,
      url: currentTab.url,
      title: currentTab.title ?? "",
      browser: detectBrowser(),
    });
    const res = await saveNote(payload);
    if (!res?.ok) {
      showStatus(errorText(res?.error), "error");
      return;
    }

    await chrome.storage.session.remove(draftKey(currentTab.url));
    noteInput.value = "";
    if (res.kept) showStatus("Saved in this browser", "ok");
    else showStatus(res.running === false ? "Saved. It will appear when you open Klipboard." : "Saved", "ok");
    await showKeptNotes();
    await loadEarlierNotes(currentTab.url);
  } catch (err) {
    showStatus(errorText(err), "error");
  } finally {
    saveBtn.disabled = false;
  }
}

/** Offer the list of kept notes only while there are any. */
async function showKeptNotes() {
  const count = (await browserNotes()).length;
  allNotesBtn.hidden = count === 0;
  allNotesBtn.textContent = `All notes in this browser (${count})`;
}

async function init() {
  allNotesBtn.addEventListener("click", async () => {
    await chrome.tabs.create({ url: chrome.runtime.getURL("notes.html") });
    window.close();
  });
  if (!navigator.platform.startsWith("Mac")) {
    document.getElementById("save-hint").textContent = "Ctrl+Enter to save";
  }
  await showKeptNotes();

  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  currentTab = tab ?? null;

  if (!currentTab || !isWebPage(currentTab.url)) {
    showStatus("This page can't be saved.", "error");
    return;
  }

  pageHostEl.textContent = new URL(currentTab.url).hostname;
  formEl.hidden = false;
  noteInput.focus();

  // Listen before anything slow: people start typing at once.
  const key = draftKey(currentTab.url);
  noteInput.addEventListener("input", () => {
    chrome.storage.session.set({ [key]: noteInput.value }).catch(() => {});
  });

  noteInput.addEventListener("keydown", (e) => {
    if ((e.metaKey || e.ctrlKey) && e.key === "Enter") {
      e.preventDefault();
      save();
    }
  });

  formEl.addEventListener("submit", (e) => {
    e.preventDefault();
    save();
  });

  const stored = await chrome.storage.session.get(key);
  if (typeof stored[key] === "string" && !noteInput.value) {
    noteInput.value = stored[key];
  }

  selectedText = await readSelection(currentTab.id);
  if (selectedText) {
    selectionEl.textContent = selectedText;
    selectionEl.hidden = false;
  }

  const moved = await moveNotesToApp();
  if (moved) {
    showStatus(`Moved ${moved} ${moved === 1 ? "note" : "notes"} from this browser to Klipboard`, "ok");
    await showKeptNotes();
  }
  await loadEarlierNotes(currentTab.url);
}

init();
