export function percent_encode(s) {
  return encodeURIComponent(s);
}

export function after(ms, callback) {
  setTimeout(callback, ms);
}

// "2026-12-04T21:56:44.140Z" -> "13:56:44" in the reader's own time zone.
export function local_time(iso) {
  const date = new Date(iso);
  return isNaN(date) ? iso : date.toLocaleTimeString([], { hour12: false });
}

// "2026-12-08T06:00:44.140Z" -> "Dec 7, 2026, 10:00 PM" in the reader's own
// time zone and locale.
export function local_moment(iso) {
  const date = new Date(iso);
  return isNaN(date)
    ? iso
    : date.toLocaleString([], { year: "numeric", month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
}

// The public copy of the site marks its page <html data-readonly>.
export function readonly() {
  return document.documentElement.hasAttribute("data-readonly");
}

// The browser's localStorage. Private mode or blocked storage throws; the page
// carries on as if nothing were stored.
export function storage_get(key) {
  try {
    return window.localStorage.getItem(key) ?? "";
  } catch {
    return "";
  }
}

export function storage_set(key, value) {
  try {
    window.localStorage.setItem(key, value);
    return true;
  } catch {
    return false;
  }
}

// Saves text as a file download, as if the browser had fetched it.
export function download_text(filename, content, mime) {
  const blob = new Blob([content], { type: mime });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  a.click();
  URL.revokeObjectURL(url);
}

export const cos = Math.cos;
export const sin = Math.sin;

// On Android the keyboard covers whatever sits at the bottom of the page. This
// asks the browser to shrink the page instead, so a bar at the bottom stays in
// sight while you type. Browsers that don't know the setting ignore it.
export function keyboard_shrinks_page() {
  const meta = document.querySelector('meta[name="viewport"]');
  if (meta && !meta.content.includes("interactive-widget")) {
    meta.content += ", interactive-widget=resizes-content";
  }
}
