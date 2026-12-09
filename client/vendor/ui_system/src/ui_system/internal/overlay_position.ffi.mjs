// DOM side of overlay positioning. The maths lives in overlay_position.gleam;
// this file measures, shows the floating element in the top layer and keeps
// calling the Gleam `reposition` callback while the element is open.

const tracked = new WeakMap();

const supportsPopover = () =>
  typeof HTMLElement !== "undefined" &&
  Object.prototype.hasOwnProperty.call(HTMLElement.prototype, "popover");

function show(el) {
  if (supportsPopover() && el.hasAttribute("popover") && el.isConnected) {
    try {
      if (!el.matches(":popover-open")) el.showPopover();
    } catch {
      // Not connected yet or already shown by someone else: the fixed
      // position fallback below still places it.
    }
  } else {
    el.setAttribute("data-ui-fallback", "");
  }
}

function hide(el) {
  if (supportsPopover() && el.hasAttribute("popover")) {
    try {
      if (el.matches(":popover-open")) el.hidePopover();
    } catch {}
  }
}

export function track(anchor, floating, reposition) {
  if (!anchor || !floating) return;
  const existing = tracked.get(floating);
  if (existing && existing.anchor === anchor) {
    existing.reposition = reposition;
    show(floating);
    reposition();
    return;
  }
  if (existing) existing.cleanup();

  const entry = { anchor, reposition, frame: 0, cleanup: () => {} };
  const schedule = () => {
    if (entry.frame) return;
    entry.frame = requestAnimationFrame(() => {
      entry.frame = 0;
      if (anchor.isConnected && floating.isConnected) entry.reposition();
    });
  };
  const options = { capture: true, passive: true };
  window.addEventListener("scroll", schedule, options);
  window.addEventListener("resize", schedule, { passive: true });
  window.visualViewport?.addEventListener("resize", schedule, { passive: true });
  const observer =
    typeof ResizeObserver === "undefined" ? null : new ResizeObserver(schedule);
  observer?.observe(anchor);
  observer?.observe(floating);

  entry.cleanup = () => {
    window.removeEventListener("scroll", schedule, options);
    window.removeEventListener("resize", schedule, { passive: true });
    window.visualViewport?.removeEventListener("resize", schedule);
    observer?.disconnect();
    if (entry.frame) cancelAnimationFrame(entry.frame);
  };
  tracked.set(floating, entry);

  show(floating);
  reposition();
}

export function untrack(floating) {
  if (!floating) return;
  const entry = tracked.get(floating);
  if (entry) {
    entry.cleanup();
    tracked.delete(floating);
  }
  hide(floating);
}

export function measure(el) {
  const r = el.getBoundingClientRect();
  return [r.x, r.y, r.width, r.height];
}

// Layout size, ignoring transforms (so an opening scale animation does not
// shrink it) but keeping fractions (offsetWidth rounds).
export function size(el) {
  const style = getComputedStyle(el);
  let width = parseFloat(style.width);
  let height = parseFloat(style.height);
  if (!Number.isFinite(width) || !Number.isFinite(height)) {
    return [el.offsetWidth, el.offsetHeight];
  }
  if (style.boxSizing !== "border-box") {
    const sum = (...names) => names.reduce((n, name) => n + (parseFloat(style[name]) || 0), 0);
    width += sum("paddingLeft", "paddingRight", "borderLeftWidth", "borderRightWidth");
    height += sum("paddingTop", "paddingBottom", "borderTopWidth", "borderBottomWidth");
  }
  return [width, height];
}

export function viewport() {
  const root = document.documentElement;
  return [0, 0, root.clientWidth || window.innerWidth, root.clientHeight || window.innerHeight];
}

export function set_min_width(el, width) {
  if (width < 0) el.style.removeProperty("min-width");
  else el.style.minWidth = `${width}px`;
}

export function place(el, x, y, placement, side, arrow) {
  el.style.left = `${x}px`;
  el.style.top = `${y}px`;
  el.style.setProperty("--ui-arrow-offset", `${Math.round(arrow)}px`);
  el.setAttribute("data-placement", placement);
  el.setAttribute("data-side", side);
}

// The floating element's computed column-gap in px: panels set it to a CSS
// variable (`column-gap: var(--gap)`), and the browser resolves rem, var()
// and calc() for us. Not a length ("normal", a percentage): `fallback`.
export function css_gap(el, fallback) {
  const value = getComputedStyle(el).columnGap;
  return value.endsWith("px") && Number.isFinite(parseFloat(value))
    ? Math.max(0, parseFloat(value))
    : fallback;
}
