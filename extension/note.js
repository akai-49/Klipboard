export const NATIVE_HOST = "com.abhishek.klipboard";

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

/** The message to show for an error or an error reply from the app. */
export function errorText(error) {
  return (typeof error === "string" ? error : error?.message) || "Could not save note.";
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
