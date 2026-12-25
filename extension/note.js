export const NATIVE_HOST = "com.abhishek.klipboard";

const CONNECT_ERROR =
  "Open Klipboard, go to Settings → Connect and turn on browser notes.";

/** Return true only for http and https page URLs. */
export function isWebPage(url) {
  if (typeof url !== "string") return false;
  try {
    const parsed = new URL(url);
    return parsed.protocol === "http:" || parsed.protocol === "https:";
  } catch {
    return false;
  }
}

/** Klipboard keeps at most this much, and refuses messages over 1 MB. */
const MAX_LENGTH = 100_000;

/** Build the native messaging payload for saving a web note. */
export function notePayload({ text, note, url, title, browser }) {
  const cleanText = (text ?? "").trim().slice(0, MAX_LENGTH);
  const cleanNote = (note ?? "").trim().slice(0, MAX_LENGTH);
  return {
    type: "save",
    text: cleanText,
    note: cleanNote || null,
    url,
    title: title ?? "",
    browser: browser ?? "",
  };
}

/** Map a native messaging or host error to a user-facing message. */
export function errorText(error) {
  const msg = typeof error === "string" ? error : (error?.message ?? "");
  const lower = msg.toLowerCase();
  if (
    lower.includes("native messaging host") ||
    lower.includes("no such native application") ||
    lower.includes("forbidden")
  ) {
    return CONNECT_ERROR;
  }
  return msg || "Could not save note.";
}

/** Best-effort browser name from user agent. */
export function detectBrowser() {
  const ua = globalThis.navigator?.userAgent ?? "";
  if (globalThis.navigator?.brave) return "Brave";
  if (ua.includes("Firefox/")) return "Firefox";
  if (ua.includes("Edg/")) return "Edge";
  if (ua.includes("Chrome/")) return "Chrome";
  return "Browser";
}

/** Selected text from any frame of the tab, or "" where scripts aren't allowed. */
export async function readSelection(tabId) {
  try {
    const results = await chrome.scripting.executeScript({
      target: { tabId, allFrames: true },
      func: () => window.getSelection()?.toString() ?? "",
    });
    return results.map((r) => r.result?.trim()).find(Boolean) ?? "";
  } catch {
    return "";
  }
}
