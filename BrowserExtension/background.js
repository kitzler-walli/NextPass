// A window without a toolbar (a site's sign-in dialog) cannot show the toolbar
// popup. The context menu and the "open-window" shortcut open the same page in
// a window of its own, told which tab to fill.

const MENU_ID = "nextpass-fill";
const PICKER_KEY = "pickerWindowId";
const PICKER_SIZE = { width: 376, height: 560 };

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({ id: MENU_ID, title: "Fill with NextPass", contexts: ["page", "frame", "editable"] });
  });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId === MENU_ID && tab?.id) openPicker(tab);
});

chrome.commands.onCommand.addListener((command, tab) => {
  if (command === "open-window" && tab?.id) openPicker(tab);
});

async function openPicker(tab) {
  const { [PICKER_KEY]: previous } = await chrome.storage.session.get(PICKER_KEY);
  if (previous !== undefined) await chrome.windows.remove(previous).catch(() => {});

  const sourceWindow = await chrome.windows.get(tab.windowId).catch(() => null);
  const position = sourceWindow?.left === undefined ? {} : {
    left: Math.max(0, sourceWindow.left + sourceWindow.width - PICKER_SIZE.width - 24),
    top: Math.max(0, sourceWindow.top + 72),
  };
  const picker = await chrome.windows.create({
    url: chrome.runtime.getURL(`popup.html?tabId=${tab.id}`),
    type: "popup",
    focused: true,
    ...PICKER_SIZE,
    ...position,
  });
  await chrome.storage.session.set({ [PICKER_KEY]: picker.id });
}
