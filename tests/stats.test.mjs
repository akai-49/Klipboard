import { test, afterEach } from "node:test";
import assert from "node:assert/strict";
import { GET } from "../api/stats.mjs";

const realFetch = globalThis.fetch;
afterEach(() => { globalThis.fetch = realFetch; delete process.env.FEEDBACK_TOKEN; });

const dmg = (name, download_count) => ({ name, download_count, browser_download_url: `https://github.com/${name}` });
const releases = [
  { assets: [dmg("Klipboard-0.2.0.dmg", 50), dmg("Klipboard.dmg", 4), dmg("appcast.xml", 90)] },
  { assets: [dmg("Klipboard-0.1.0.dmg", 7), dmg("Klipboard.dmg", 3)] },
];
const github = (url) => Response.json(url.includes("/releases") ? releases : { stargazers_count: 5 });

test("counts only Klipboard.dmg and lets Vercel share the answer", async () => {
  globalThis.fetch = async (url) => github(url);
  const response = await GET();
  assert.deepEqual(await response.json(), { downloads: 7, stars: 5, uncounted: "https://github.com/Klipboard-0.2.0.dmg" });
  assert.match(response.headers.get("cache-control"), /s-maxage=600/);
});

test("still works when the token has expired", async () => {
  process.env.FEEDBACK_TOKEN = "old";
  globalThis.fetch = async (url, { headers }) => headers.authorization ? new Response("", { status: 401 }) : github(url);
  assert.equal((await GET()).status, 200);
});

test("a GitHub failure is reported and not kept", async () => {
  globalThis.fetch = async () => new Response("", { status: 403 });
  const response = await GET();
  assert.equal(response.status, 502);
  assert.equal(response.headers.get("cache-control"), "no-store");
});
