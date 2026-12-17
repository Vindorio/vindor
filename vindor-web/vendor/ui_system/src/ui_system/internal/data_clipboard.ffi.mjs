// Clipboard and timer helpers for ui_system/copy_button.

export function write_text(text) {
  try {
    globalThis.navigator?.clipboard?.writeText(text)?.catch?.(() => {});
  } catch {}
}

export function set_timeout(ms, callback) {
  globalThis.setTimeout?.(() => callback(), ms);
}
