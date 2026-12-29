import { isWebPage, notePayload, detectBrowser, readSelection } from "./note.js";
import { saveNote, moveNotesToApp } from "./store.js";

const MENU_ID = "save-to-klipboard";

chrome.runtime.onInstalled.addListener(async () => {
  await chrome.contextMenus.removeAll();
  chrome.contextMenus.create({
    id: MENU_ID,
    title: "Save to Klipboard",
    contexts: ["selection", "page"],
  });
});

/** Briefly show a status badge on the tab action icon. */
async function flashBadge(tabId, text, color) {
  await chrome.action.setBadgeBackgroundColor({ color, tabId });
  await chrome.action.setBadgeText({ text, tabId });
  setTimeout(() => {
    chrome.action.setBadgeText({ text: "", tabId }).catch(() => {});
  }, 2000);
}

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
  if (info.menuItemId !== MENU_ID || !tab?.id) return;
  if (!isWebPage(tab.url)) {
    await flashBadge(tab.id, "!", "#dc2626");
    return;
  }

  try {
    const text = info.selectionText?.trim() || (await readSelection(tab.id));
    const payload = notePayload({
      text,
      note: "",
      url: tab.url,
      title: tab.title ?? "",
      browser: detectBrowser(),
    });
    const response = await saveNote(payload);
    if (response?.ok) {
      await flashBadge(tab.id, "✓", "#16a34a");
      if (!response.kept) await moveNotesToApp();
    } else {
      await flashBadge(tab.id, "!", "#dc2626");
    }
  } catch {
    await flashBadge(tab.id, "!", "#dc2626");
  }
});
