# NextPass Browser Extension

Chromium (Manifest V3) extension for Brave and Chrome on macOS: a toolbar popup that lists the NextPass entries for the current site, searches the whole vault, and fills the login. In a sign-in dialog that has no toolbar, the same list opens in a small window of its own. It talks to the running NextPass Mac app on `127.0.0.1:19735`; the app accepts only requests carrying this extension's origin, holds the database, and decides what the extension may see. Design and rules: `../KeeForge/Services/BrowserBridge/AGENTS.md`.

## Set up (unpacked, for personal use)

1. In the browser: `brave://extensions` (or `chrome://extensions`), turn on Developer mode, **Load unpacked**, pick this folder. The ID must read `epimjjjokklkgjpjeceehckbmmppnmhd` (fixed by `key` in `manifest.json`) — NextPass accepts that origin only.
2. In NextPass: Settings ▸ AutoFill ▸ turn on **Allow Browser Extension** (off by default; NextPass does not listen otherwise).
3. With NextPass running, open the extension (toolbar icon or ⌘⇧L), choose **Connect to NextPass**, and allow it in NextPass only if its dialog shows the same code as the popup.

## Sign-in dialogs without a toolbar

Some sites open the login in a separate dialog window (ID Austria does). Such a window has no toolbar, and the browser refuses to show a toolbar popup there, so ⌘⇧L does nothing. Use either of these in the dialog:

- Right-click the page and choose **Fill with NextPass**.
- Press ⌘⇧K. If the browser did not assign it (another shortcut already uses it), set one for "Open NextPass in a window" at `brave://extensions/shortcuts`.

NextPass opens in a small window beside the dialog and fills the dialog's page. It closes after filling, with Escape, or when you open it for another page.

## Behavior

- Fills only frames on the page's own site (registrable domain via the Public Suffix List, so Apple's `idmsa.apple.com` sign-in frame fills on `account.apple.com`). When the login form comes from another site's frame (ID Austria loads it from `service.a-trust.at`), the popup names that site and fills there only after you allow it; the extension remembers that for the page's site only.
- **Password** asks NextPass to copy the password, so it gets the app's clipboard handling (hidden from clipboard managers, cleared after the timeout and on lock) and never passes through the browser. **User** copies the username directly.
- `background.js` is the service worker behind the context menu and the ⌘⇧K shortcut. It only opens `popup.html` for a tab; it does not talk to NextPass and holds no secrets.
- Permissions: `contextMenus` (the **Fill with NextPass** item), `scripting` + access to all http(s) sites (fill the page and its embedded sign-in frames — the browser asks once, at install, like KeePassXC and Strongbox; no content scripts, so nothing runs in a page until you fill), `webNavigation` (the tab's real frame addresses — an iframe's `src` goes stale after a redirect, and filling frame by frame keeps one inaccessible frame from blocking the rest), `storage` (cross-site allowances), `127.0.0.1:19735` (NextPass).
- The popup's footer shows this browser's connection ID; NextPass lists the same ID beside the browser in Settings ▸ AutoFill, where each connected browser can be removed on its own.
- Pairing uses ECDH key agreement; the shared secret never travels to NextPass, and every request and answer is signed with it (protocol v2, see the AGENTS.md linked above).
- Stored in the extension: the pairing secret as a non-extractable WebCrypto key in IndexedDB (it survives browser restarts, so you connect once; the key's bytes are in the browser profile on disk but no script can read them; remove the browser in NextPass Settings to end the pairing), and the cross-site frames you allowed in `chrome.storage.local`.
- Version 2.x needs NextPass 1.20 or later. After updating to 2.1.0, connect once more; from then on the pairing is kept.
- `vendor/tldts/` is [tldts](https://github.com/remusao/tldts) 7.4.16 (MIT), the Public Suffix List lookup, copied from the npm package's `dist/index.umd.min.js`.
- English only for now.
