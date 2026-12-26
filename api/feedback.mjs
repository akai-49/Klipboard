// Receives the form on the website and saves it as an issue in a private repository.
// FEEDBACK_TOKEN (Vercel setting): a GitHub token that can only write issues in that repository.
// ponytail: no limit per visitor here; Vercel's free firewall rule covers it if spam starts.
const REPOSITORY = "akai-49/klipboard-feedback";
const KINDS = { problem: "Problem", idea: "Idea", feedback: "Feedback" };
const LIMITS = { message: 5000, version: 60, email: 200, website: 200 };

export async function POST(request) {
  if (request.headers.get("origin") !== new URL(request.url).origin) return answer(403, "Please use the form on the website.");

  const form = readForm(await request.text());
  if (!form) return answer(400, "Please check the form and try again.");
  // People can't see this field, so only robots fill it in.
  if (form.website) return answer(200);
  if (!process.env.FEEDBACK_TOKEN) return answer(503, "The form isn't working right now.");

  return (await save(form)) ? answer(200) : answer(502, "Your message couldn't be sent. Please try again.");
}

function readForm(text) {
  let data;
  try { data = JSON.parse(text); } catch { return null; }
  if (!data || !Object.hasOwn(KINDS, data.kind)) return null;

  const form = { kind: KINDS[data.kind] };
  for (const [name, limit] of Object.entries(LIMITS)) {
    const value = data[name] ?? "";
    if (typeof value !== "string" || value.length > limit) return null;
    form[name] = value.trim();
  }
  if (!form.message || (form.email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(form.email))) return null;
  return form;
}

async function save({ kind, message, version, email }) {
  const title = message.replace(/\s+/g, " ").replaceAll("@", "").slice(0, 70);
  const body = `**Message**\n\n${asWritten(message)}\n\n**Klipboard version**\n\n${asWritten(version || "not given")}\n\n**Reply to**\n\n${asWritten(email || "not given")}`;
  try {
    const response = await fetch(`https://api.github.com/repos/${REPOSITORY}/issues`, {
      method: "POST",
      headers: {
        accept: "application/vnd.github+json",
        authorization: `Bearer ${process.env.FEEDBACK_TOKEN}`,
        "user-agent": "klipboard-website",
        "x-github-api-version": "2022-11-28",
      },
      body: JSON.stringify({ title: `[${kind}] ${title}`, body }),
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) console.error("GitHub refused the message:", response.status);
    return response.ok;
  } catch (error) {
    console.error("GitHub could not be reached:", error.message);
    return false;
  }
}

/** GitHub shows indented lines as plain text, so nobody can add pictures or mention people. */
function asWritten(text) {
  return text.split(/\r\n|\r|\n/).map((line) => `    ${line}`).join("\n");
}

function answer(status, error) {
  return Response.json(error ? { ok: false, error } : { ok: true }, { status });
}
