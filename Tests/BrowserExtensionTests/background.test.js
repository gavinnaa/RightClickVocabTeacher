const assert = require("node:assert/strict");

const createdMenus = [];
const createdTabs = [];
const listeners = {
  onClicked: [],
  onInstalled: [],
  onStartup: []
};

globalThis.chrome = {
  contextMenus: {
    removeAll(callback) {
      createdMenus.length = 0;
      callback();
    },
    create(menu) {
      createdMenus.push(menu);
    },
    onClicked: {
      addListener(listener) {
        listeners.onClicked.push(listener);
      }
    }
  },
  runtime: {
    onInstalled: {
      addListener(listener) {
        listeners.onInstalled.push(listener);
      }
    },
    onStartup: {
      addListener(listener) {
        listeners.onStartup.push(listener);
      }
    }
  },
  tabs: {
    create(tab) {
      createdTabs.push(tab);
    }
  }
};

const background = require("../../BrowserExtension/background.js");

assert.deepEqual(createdMenus, [
  {
    id: background.MENU_ID,
    title: "查释义并朗读「%s」",
    contexts: ["selection"]
  }
]);
assert.equal(listeners.onClicked.length, 1);
assert.equal(listeners.onInstalled.length, 1);
assert.equal(listeners.onStartup.length, 1);

assert.equal(background.normalizeSelection("  “Apple!”  "), "Apple");
assert.equal(background.normalizeSelection("\nlook   up\tword\n"), "look up word");
assert.equal(background.normalizeSelection("one two three four five six seven"), null);
assert.equal(background.normalizeSelection("苹果"), null);
assert.equal(background.normalizeSelection("a".repeat(background.MAX_SELECTION_LENGTH + 1)), null);

assert.equal(
  background.buildLookupURL("hello world"),
  "rightclickvocabteacher://lookup?text=hello%20world"
);

listeners.onClicked[0]({
  menuItemId: background.MENU_ID,
  selectionText: "  “hello world!”  "
});
assert.deepEqual(createdTabs, [
  {
    url: "rightclickvocabteacher://lookup?text=hello%20world",
    active: false
  }
]);

listeners.onClicked[0]({
  menuItemId: background.MENU_ID,
  selectionText: "苹果"
});
assert.equal(createdTabs.length, 1);

listeners.onClicked[0]({
  menuItemId: "other-menu",
  selectionText: "apple"
});
assert.equal(createdTabs.length, 1);

console.log("Browser extension tests passed.");
