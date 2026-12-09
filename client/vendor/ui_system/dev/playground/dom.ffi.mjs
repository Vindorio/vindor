export function get_hash() {
  return globalThis.location?.hash ?? "";
}

export function on_hash_change(callback) {
  globalThis.addEventListener?.("hashchange", () => callback(get_hash()));
}

export function set_root_attribute(name, value) {
  globalThis.document?.documentElement.setAttribute(name, value);
}

export function load(key, fallback) {
  try {
    return globalThis.localStorage?.getItem("ui_system:" + key) ?? fallback;
  } catch {
    return fallback;
  }
}

export function save(key, value) {
  try {
    globalThis.localStorage?.setItem("ui_system:" + key, value);
  } catch {}
}

export function copy(text) {
  globalThis.navigator?.clipboard?.writeText(text);
}

export function scroll_top() {
  globalThis.document?.querySelector(".pg-main")?.scrollTo?.({ top: 0 });
}
