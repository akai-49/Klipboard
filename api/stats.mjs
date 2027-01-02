// The download and star numbers on the website. Vercel keeps each answer for 10 minutes and shares it,
// because GitHub allows only 60 requests an hour from one address.
const API = "https://api.github.com/repos/akai-49/Klipboard";

export async function GET() {
  try {
    // Only the newest 100 releases are counted.
    const [repo, releases] = await Promise.all([read(API), read(`${API}/releases?per_page=100`)]);
    // Klipboard.dmg is what people download; app updates and Homebrew use the files with a version in the name.
    const downloads = releases.flatMap((release) => release.assets)
      .filter((asset) => asset.name === "Klipboard.dmg")
      .reduce((sum, asset) => sum + asset.download_count, 0);
    const uncounted = releases[0]?.assets.find((asset) => /^Klipboard-.*\.dmg$/.test(asset.name))?.browser_download_url;
    return Response.json({ downloads, stars: repo.stargazers_count, uncounted }, {
      headers: { "cache-control": "public, max-age=0, s-maxage=600, stale-while-revalidate=86400" },
    });
  } catch (error) {
    console.error("No numbers from GitHub:", error.message);
    return Response.json({ error: "No numbers right now." }, { status: 502, headers: { "cache-control": "no-store" } });
  }
}

/** The form's token only raises GitHub's limit here. These numbers are public, so they also work without it. */
async function read(url) {
  const headers = { accept: "application/vnd.github+json", "user-agent": "klipboard-website" };
  const ask = (extra) => fetch(url, { headers: { ...headers, ...extra }, signal: AbortSignal.timeout(4000) });
  const token = process.env.FEEDBACK_TOKEN;
  let response = await ask(token && { authorization: `Bearer ${token}` });
  if (!response.ok && token) response = await ask();
  if (!response.ok) throw new Error(`status ${response.status}`);
  return response.json();
}
