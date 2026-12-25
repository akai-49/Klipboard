import test from "node:test";
import assert from "node:assert/strict";
import { isWebPage, notePayload, errorText } from "./note.js";

test("isWebPage accepts http and https URLs only", () => {
  assert.equal(isWebPage("https://a.com"), true);
  assert.equal(isWebPage("http://localhost:3000/path"), true);
  for (const u of ["chrome://extensions", "about:blank", "file:///a", undefined]) {
    assert.equal(isWebPage(u), false);
  }
});

test("notePayload trims text and normalizes empty note to null", () => {
  assert.deepEqual(
    notePayload({ text: " q ", note: "", url: "https://a.com", title: "A", browser: "Chrome" }),
    { type: "save", text: "q", note: null, url: "https://a.com", title: "A", browser: "Chrome" }
  );
  assert.deepEqual(
    notePayload({ text: "q", note: "  my note  ", url: "https://a.com", title: "A", browser: "Firefox" }),
    { type: "save", text: "q", note: "my note", url: "https://a.com", title: "A", browser: "Firefox" }
  );
});

test("errorText guides user to Settings → Connect when host is missing", () => {
  assert.match(errorText({ message: "Specified native messaging host not found." }), /Settings → Connect/);
  assert.match(errorText({ message: "No such native application com.abhishek.klipboard" }), /Settings → Connect/);
  assert.equal(errorText({ message: "Something else" }), "Something else");
});

test("notePayload shortens very long text", () => {
  const payload = notePayload({ text: "a".repeat(200_000), note: "b".repeat(200_000), url: "https://a.com" });
  assert.equal(payload.text.length, 100_000);
  assert.equal(payload.note.length, 100_000);
});
