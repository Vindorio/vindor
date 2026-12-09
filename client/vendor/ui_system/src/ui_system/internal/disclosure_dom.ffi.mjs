// DOM helpers for the disclosure widgets. Every function takes the
// component's shadow root (or the document) as `root`.

export function is_same(a, b) {
  return a === b;
}

export function focus(root, selector) {
  const el = root?.querySelector?.(selector);
  if (el && typeof el.focus === "function") el.focus();
}

// Place `.ui-tabs-indicator` under the selected tab, in the tab list's
// coordinates (the list is the indicator's containing block). The underline
// spans the label, as on Bluesky; the pills thumb and the vertical bar span
// the whole tab.
export function sync_indicator(root) {
  const indicator = root?.querySelector?.(".ui-tabs-indicator");
  const list = root?.querySelector?.(".ui-tabs-list");
  if (!indicator || !list) return;
  const tab = list.querySelector('.ui-tabs-tab[aria-selected="true"]');
  if (!tab) {
    indicator.style.setProperty("--_w", "0px");
    indicator.style.setProperty("--_h", "0px");
    return;
  }
  const whole =
    root.host?.classList.contains("ui-tabs-pills") ||
    list.getAttribute("aria-orientation") === "vertical";
  const target = whole ? tab : tab.querySelector(".ui-tabs-label") ?? tab;
  const outer = list.getBoundingClientRect();
  const inner = target.getBoundingClientRect();
  const x = inner.left - outer.left - list.clientLeft + list.scrollLeft;
  const y = inner.top - outer.top - list.clientTop + list.scrollTop;
  indicator.style.setProperty("--_x", `${x}px`);
  indicator.style.setProperty("--_y", `${y}px`);
  indicator.style.setProperty("--_w", `${inner.width}px`);
  indicator.style.setProperty("--_h", `${inner.height}px`);
  // Only animate moves after the first placement, so the indicator does not
  // slide in from the corner when the tabs first appear.
  if (!indicator.hasAttribute("data-ready") && inner.width > 0) {
    requestAnimationFrame(() => indicator.setAttribute("data-ready", ""));
  }
}

const observers = new WeakMap();

export function watch_indicator(root) {
  if (!root || typeof ResizeObserver === "undefined") return;
  const list = root.querySelector(".ui-tabs-list");
  if (!list) return;
  let observer = observers.get(root);
  if (!observer) {
    observer = new ResizeObserver(() => sync_indicator(root));
    observers.set(root, observer);
  }
  observer.disconnect();
  observer.observe(list);
  for (const tab of list.querySelectorAll(".ui-tabs-tab")) observer.observe(tab);
}

// Dispatch `name` (bubbling, composed, detail `{ name: value }`) on the
// host's light-DOM child in slot `slot`, so listeners on that child and on
// the host both hear it.
export function dispatch_on_slotted(root, slot, name, value) {
  const el = root?.host?.querySelector?.(`:scope > [slot="${CSS.escape(slot)}"]`);
  if (!el) return;
  el.dispatchEvent(
    new CustomEvent(name, { bubbles: true, composed: true, detail: { name: value } }),
  );
}
