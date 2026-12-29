import { NATIVE_HOST } from "./note.js";

const PREFIX = "note:";
const askApp = (message) => chrome.runtime.sendNativeMessage(NATIVE_HOST, message);
const withoutHash = (url) => url.split("#")[0];

/** Save to the Klipboard app, or in this browser when the app can't be reached. */
export async function saveNote(payload) {
  try {
    return await askApp(payload);
  } catch {
    const id = PREFIX + crypto.randomUUID();
    await chrome.storage.local.set({ [id]: { ...payload, id, savedAt: Date.now() } });
    return { ok: true, kept: true };
  }
}

/** Earlier notes for a page, from the app or from this browser. */
export async function listNotes(url) {
  try {
    return await askApp({ type: "list", url });
  } catch {
    const notes = (await browserNotes()).filter((n) => withoutHash(n.url) === withoutHash(url));
    return { ok: true, notes: notes.map((n) => ({ text: n.text, note: n.note, date: n.savedAt })) };
  }
}

/** Notes kept in this browser, newest first. */
export async function browserNotes() {
  const stored = await chrome.storage.local.get(null);
  return Object.entries(stored)
    .filter(([key]) => key.startsWith(PREFIX))
    .map(([, note]) => note)
    .sort((a, b) => b.savedAt - a.savedAt);
}

export const deleteNote = (id) => chrome.storage.local.remove(id);

/** Hand kept notes to the app once it is installed. Each is removed only after the app has it. */
export async function moveNotesToApp() {
  let moved = 0;
  for (const note of (await browserNotes()).reverse()) {
    try {
      if (!(await askApp(note))?.ok) continue;
    } catch {
      break;
    }
    await deleteNote(note.id);
    moved += 1;
  }
  return moved;
}
