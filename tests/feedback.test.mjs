import assert from "node:assert/strict";
import test, { beforeEach } from "node:test";
import { POST } from "../api/feedback.mjs";

let sent, status;
beforeEach(() => {
  sent = []; status = 201;
  process.env.FEEDBACK_TOKEN = "test-token";
  globalThis.fetch = async (url, options) => {
    sent.push({ url, headers: options.headers, ...JSON.parse(options.body) });
    return new Response("{}", { status });
  };
});
const site = "https://klipboard-beryl.vercel.app";
const post = (body, headers = {}) => POST(new Request(`${site}/api/feedback`, {
  method: "POST", body: typeof body === "string" ? body : JSON.stringify(body),
  headers: { "content-type": "application/json", origin: site, ...headers },
}));
const good = { kind: "problem", message: "Pasting does nothing in Notes.", version: "0.7.0", email: "a@example.com" };

test("a message goes to the private repository", async () => {
  assert.equal((await post(good)).status, 200);
  assert.equal(sent[0].url, "https://api.github.com/repos/akai-49/klipboard-feedback/issues");
  assert.equal(sent[0].headers.authorization, "Bearer test-token");
  assert.equal(sent[0].title, "[Problem] Pasting does nothing in Notes.");
  for (const part of ["Pasting does nothing", "0.7.0", "a@example.com"]) assert.ok(sent[0].body.includes(part));
});
test("email and version are optional", async () => {
  assert.equal((await post({ kind: "idea", message: "Please add folders." })).status, 200);
});
test("text can't mention people or add links and pictures", async () => {
  await post({ ...good, message: "Hi @someone\n![x](https://evil.example/a.png)\n```\nend" });
  // Indented lines are shown by GitHub exactly as written.
  for (const line of ["    Hi @someone", "    ![x](https://evil.example/a.png)", "    ```"]) assert.ok(sent[0].body.includes(line));
  assert.ok(!sent[0].title.includes("@"));
});
test("wrong input is refused and nothing is sent", async () => {
  const bad = [
    {}, { ...good, kind: "other" }, { ...good, message: "  " }, { ...good, message: "x".repeat(5001) },
    { ...good, message: ["a"] }, { ...good, email: "not an address" }, { ...good, version: "x".repeat(61) }, "{", "null", "[]",
  ];
  for (const body of bad) assert.equal((await post(body)).status, 400, JSON.stringify(body).slice(0, 60));
  assert.equal(sent.length, 0);
});
test("other websites can't use the form", async () => {
  assert.equal((await post(good, { origin: "https://evil.example" })).status, 403);
  assert.equal((await POST(new Request(`${site}/api/feedback`, { method: "POST", body: JSON.stringify(good) }))).status, 403);
  assert.equal(sent.length, 0);
});
test("a robot that fills the hidden field is ignored quietly", async () => {
  assert.equal((await post({ ...good, website: "spam" })).status, 200);
  assert.equal(sent.length, 0);
});
test("a failure is reported, never as success", async () => {
  status = 401; assert.equal((await post(good)).status, 502);
  globalThis.fetch = async () => { throw new Error("offline"); };
  assert.equal((await post(good)).status, 502);
  delete process.env.FEEDBACK_TOKEN; assert.equal((await post(good)).status, 503);
});
