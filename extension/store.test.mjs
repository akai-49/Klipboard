import test, { beforeEach } from "node:test";
import assert from "node:assert/strict";
import { saveNote, listNotes, browserNotes, deleteNote, moveNotesToApp } from "./store.js";

const NOTE = { type: "save", text: "q", note: null, url: "https://a.com/x", title: "A", browser: "Firefox" };
let data, app;

/** `app` answers like the Mac app; undefined means it isn't installed. */
beforeEach(() => {
  data = {};
  app = undefined;
  globalThis.chrome = {
    runtime: {
      sendNativeMessage: async (_host, message) => {
        if (!app) throw new Error("No such native application com.abhishek.klipboard");
        return app(message);
      },
    },
    storage: {
      local: {
        get: async () => structuredClone(data),
        set: async (items) => void Object.assign(data, structuredClone(items)),
        remove: async (key) => void delete data[key],
      },
    },
  };
});

test("without the app, a note is kept in the browser and listed for its page", async () => {
  assert.deepEqual(await saveNote(NOTE), { ok: true, kept: true });
  await saveNote({ ...NOTE, text: "other", url: "https://b.com/" });
  const { notes } = await listNotes("https://a.com/x");
  assert.deepEqual(notes.map((n) => n.text), ["q"]);
  assert.ok(notes[0].date);
  assert.equal((await browserNotes()).length, 2);
});

test("with the app, nothing is kept in the browser", async () => {
  app = () => ({ ok: true, running: true });
  assert.deepEqual(await saveNote(NOTE), { ok: true, running: true });
  assert.equal((await browserNotes()).length, 0);
});

test("a note the app refuses is reported, not kept", async () => {
  app = () => ({ ok: false, error: "Could not save note." });
  assert.deepEqual(await saveNote(NOTE), { ok: false, error: "Could not save note." });
  assert.equal((await browserNotes()).length, 0);
});

test("full browser storage is an error, never a success", async () => {
  chrome.storage.local.set = async () => { throw new Error("quota"); };
  await assert.rejects(saveNote(NOTE), /quota/);
});

test("notes move to the app once it is there, oldest first and with their date", async () => {
  await saveNote({ ...NOTE, text: "1" });
  await saveNote({ ...NOTE, text: "2" });
  const [newest, oldest] = await browserNotes();
  data[oldest.id].savedAt = 1000;
  assert.equal(await moveNotesToApp(), 0);
  assert.equal((await browserNotes()).length, 2, "kept while there is no app");

  const got = [];
  app = (m) => { got.push(m); return { ok: true, running: true }; };
  assert.equal(await moveNotesToApp(), 2);
  assert.deepEqual(got.map((m) => m.text), [oldest.text, newest.text]);
  assert.equal(got[0].savedAt, 1000);
  assert.equal((await browserNotes()).length, 0);
});

test("a note the app won't take stays in the browser", async () => {
  await saveNote(NOTE);
  app = () => ({ ok: false, error: "no" });
  assert.equal(await moveNotesToApp(), 0);
  assert.equal((await browserNotes()).length, 1);
});

test("deleteNote removes only that note, and other stored data isn't a note", async () => {
  await saveNote(NOTE);
  await saveNote({ ...NOTE, text: "keep" });
  data.other = { text: "not a note" };
  const [first] = (await browserNotes()).filter((n) => n.text === "q");
  await deleteNote(first.id);
  assert.deepEqual((await browserNotes()).map((n) => n.text), ["keep"]);
});
