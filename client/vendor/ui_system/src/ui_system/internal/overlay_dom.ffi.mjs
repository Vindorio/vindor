// DOM helpers shared by the overlay widgets (popover, tooltip, combobox,
// menu). Functions take the component's shadow root as `root`; light-DOM
// children (trigger, content, items) are found under `root.host`.

import { Ok, Error, toList } from "../../gleam.mjs";

const FOCUSABLE =
  'button, [href], input, select, textarea, summary, [tabindex]:not([tabindex="-1"])';

export function is_same(a, b) {
  return a === b;
}

// The shadow-DOM element matching `selector`.
export function inner(root, selector) {
  const el = root?.querySelector?.(selector);
  return el ? new Ok(el) : new Error(undefined);
}

// The light-DOM child in slot `name`.
export function slotted(root, name) {
  const el = root?.host?.querySelector?.(`:scope > [slot="${name}"]`);
  return el ? new Ok(el) : new Error(undefined);
}

// The element that really is the trigger: the first focusable element in the
// trigger slot's wrapper (or the wrapper itself when it is focusable).
export function trigger(root) {
  const wrapper = root?.host?.querySelector?.(':scope > [slot="trigger"]');
  if (!wrapper) return new Error(undefined);
  const el = wrapper.matches(FOCUSABLE)
    ? wrapper
    : wrapper.querySelector(FOCUSABLE) ?? wrapper.firstElementChild ?? wrapper;
  return new Ok(el);
}

let counter = 0;

export function ensure_id(el, prefix) {
  if (!el.id) el.id = `${prefix}-${++counter}`;
  return el.id;
}

export function set_attribute(el, name, value) {
  if (el.getAttribute(name) !== value) el.setAttribute(name, value);
}

export function remove_attribute(el, name) {
  el.removeAttribute(name);
}

export function focus(el) {
  if (el && typeof el.focus === "function") el.focus();
}

// The elements matching `selector` among the host's light-DOM descendants.
export function light_all(root, selector) {
  return toList(Array.from(root?.host?.querySelectorAll?.(selector) ?? []));
}

export function attribute(el, name) {
  return el.getAttribute(name) ?? "";
}

export function has_attribute(el, name) {
  return el.hasAttribute(name);
}

export function text(el) {
  return (el.textContent ?? "").trim();
}

export function scroll_into_view(el) {
  el?.scrollIntoView?.({ block: "nearest" });
}

export function after(ms, callback) {
  setTimeout(callback, ms);
}

// WATCHING LIGHT-DOM CHILDREN -------------------------------------------------

const observers = new WeakMap();

// Call `callback` now and whenever the host's light DOM changes.
export function observe(root, callback) {
  const host = root?.host;
  if (!host) return;
  observers.get(host)?.disconnect();
  const observer = new MutationObserver(() => callback());
  observer.observe(host, {
    childList: true,
    subtree: true,
    attributes: true,
    characterData: true,
  });
  observers.set(host, observer);
  callback();
}

export function unobserve(root) {
  const host = root?.host;
  if (!host) return;
  observers.get(host)?.disconnect();
  observers.delete(host);
}

// HOVER ON THE HOST -----------------------------------------------------------

const hovers = new WeakMap();

export function listen_hover(root, on_enter, on_leave) {
  const host = root?.host;
  if (!host || hovers.has(host)) return;
  const enter = (event) => {
    if (event.pointerType !== "touch") on_enter();
  };
  const leave = (event) => {
    if (event.pointerType !== "touch") on_leave();
  };
  host.addEventListener("pointerenter", enter);
  host.addEventListener("pointerleave", leave);
  hovers.set(host, () => {
    host.removeEventListener("pointerenter", enter);
    host.removeEventListener("pointerleave", leave);
  });
}

export function unlisten_hover(root) {
  const host = root?.host;
  if (!host) return;
  hovers.get(host)?.();
  hovers.delete(host);
}

// DISMISS LAYERS --------------------------------------------------------------
//
// Open overlays form a stack. Escape dismisses only the top layer (unless a
// widget already handled it and called preventDefault). A pointer press
// outside an overlay's host dismisses that overlay; a press inside a nested
// overlay counts as inside every overlay that contains it in the DOM.

const layers = [];

function on_key(event) {
  if (event.key !== "Escape" || event.defaultPrevented) return;
  for (let i = layers.length - 1; i >= 0; i--) {
    const layer = layers[i];
    if (layer.escape) {
      event.preventDefault();
      layer.dismiss("escape");
      return;
    }
  }
}

function on_pointer(event) {
  const path = event.composedPath();
  for (const layer of [...layers].reverse()) {
    if (layer.outside && !path.includes(layer.host)) layer.dismiss("outside");
  }
}

function sync_listeners() {
  if (layers.length) {
    document.addEventListener("keydown", on_key);
    document.addEventListener("pointerdown", on_pointer, true);
  } else {
    document.removeEventListener("keydown", on_key);
    document.removeEventListener("pointerdown", on_pointer, true);
  }
}

export function push_layer(root, outside, escape, dismiss) {
  const host = root?.host;
  if (!host) return;
  const existing = layers.find((layer) => layer.host === host);
  if (existing) {
    Object.assign(existing, { outside, escape, dismiss });
    return;
  }
  layers.push({ host, outside, escape, dismiss });
  sync_listeners();
}

export function remove_layer(root) {
  const host = root?.host;
  const index = layers.findIndex((layer) => layer.host === host);
  if (index >= 0) layers.splice(index, 1);
  sync_listeners();
}

// Whether the host element has an attribute, for presence-only boolean
// attributes (`equal-width=""`) that on_attribute_change cannot tell apart
// from a removed one.
export function host_has_attribute(root, name) {
  const host = root?.host;
  return !!host && host.hasAttribute(name) && host.getAttribute(name) !== "false";
}
