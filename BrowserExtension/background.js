const MENU_ID = "rightclickvocabteacher-lookup";
const MAX_SELECTION_LENGTH = 500;

function createContextMenu() {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: MENU_ID,
      title: "查释义并朗读「%s」",
      contexts: ["selection"]
    });
  });
}

chrome.runtime.onInstalled.addListener(createContextMenu);
chrome.runtime.onStartup.addListener(createContextMenu);
createContextMenu();

chrome.contextMenus.onClicked.addListener((info) => {
  if (info.menuItemId !== MENU_ID || !info.selectionText) {
    return;
  }

  const selectedText = info.selectionText.trim().slice(0, MAX_SELECTION_LENGTH);
  if (!selectedText) {
    return;
  }

  const lookupURL = `rightclickvocabteacher://lookup?text=${encodeURIComponent(selectedText)}`;
  chrome.tabs.create({ url: lookupURL, active: false });
});
