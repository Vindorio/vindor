// DOM helpers for the motion and overlay widgets: ticker, reveal, dialog and
// toaster. Each function takes the component's shadow root (what Lustre passes
// to `effect.before_paint` / `after_paint`) and works on its host element.

const hostOf = (root) => root?.host ?? root;

// TIME ------------------------------------------------------------------------

export function now() {
  return globalThis.performance?.now() ?? Date.now();
}

export function after(ms, callback) {
  globalThis.setTimeout(() => callback(), Math.max(0, ms));
}

export function prefers_reduced_motion() {
  return (
    globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false
  );
}

// Call `on_frame(progress)` once per animation frame, with progress running
// from 0 to 1 over `duration` ms. Reduced motion (or no duration) jumps
// straight to 1.
export function animate(duration, on_frame) {
  const raf = globalThis.requestAnimationFrame;
  if (!raf || duration <= 0 || prefers_reduced_motion()) {
    on_frame(1);
    return;
  }

  let start = null;
  const step = (time) => {
    if (start === null) start = time;
    const progress = Math.min(1, (time - start) / duration);
    on_frame(progress);
    if (progress < 1) raf(step);
  };
  raf(step);
}

// VISIBILITY ------------------------------------------------------------------

// Report whether the host is in the viewport. Without IntersectionObserver
// the host counts as visible straight away.
export function observe_visibility(root, callback) {
  const host = hostOf(root);
  unobserve_visibility(root);

  if (!globalThis.IntersectionObserver) {
    callback(true);
    return;
  }

  const observer = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) callback(entry.isIntersecting);
    },
    { threshold: 0.15 },
  );
  observer.observe(host);
  host.__uiRevealObserver = observer;
}

export function unobserve_visibility(root) {
  const host = hostOf(root);
  host.__uiRevealObserver?.disconnect();
  host.__uiRevealObserver = undefined;
}

// DIALOG ----------------------------------------------------------------------

let dialogIds = 0;

function ownedBy(dialog, element) {
  return element && element.closest("dialog") === dialog;
}

function label(dialog, selector, attribute) {
  if (dialog.hasAttribute(attribute)) return;
  if (attribute === "aria-labelledby" && dialog.hasAttribute("aria-label")) {
    return;
  }

  const target = [...dialog.querySelectorAll(selector)].find((element) =>
    ownedBy(dialog, element),
  );
  if (!target) return;
  if (!target.id) target.id = `ui-dialog-${++dialogIds}`;
  dialog.setAttribute(attribute, target.id);
}

function listen(host, dialog, dismiss) {
  if (host.__uiDialog === dialog) return;
  host.__uiDialog = dialog;

  // Escape: keep the dialog open and ask the app to close it.
  dialog.addEventListener("cancel", (event) => {
    event.preventDefault();
    host.__uiDialogDismiss?.("escape");
  });

  // Closed some other way (a `<form method="dialog">`, or the browser forcing
  // it): tell the app if it still wants the dialog open.
  dialog.addEventListener("close", () => {
    if (host.__uiDialogWant) host.__uiDialogDismiss?.("close");
    restoreFocus(host, dialog);
  });

  // Backdrop: a press that starts and ends outside the panel's box.
  const outside = (event) => {
    if (event.target !== dialog) return false;
    const box = dialog.getBoundingClientRect();
    return (
      event.clientX < box.left ||
      event.clientX > box.right ||
      event.clientY < box.top ||
      event.clientY > box.bottom
    );
  };
  let pressedOutside = false;
  dialog.addEventListener("pointerdown", (event) => {
    pressedOutside = outside(event);
  });
  dialog.addEventListener("click", (event) => {
    if (pressedOutside && outside(event)) {
      host.__uiDialogDismiss?.("backdrop");
    } else {
      const button = event.target.closest?.("[data-ui-dialog-close]");
      if (button && ownedBy(dialog, button)) {
        host.__uiDialogDismiss?.(button.dataset.uiDialogClose || "button");
      }
    }
    pressedOutside = false;
  });
}

function restoreFocus(host, dialog) {
  const opener = host.__uiDialogOpener;
  host.__uiDialogOpener = undefined;
  const active = globalThis.document.activeElement;
  const lost =
    !active || active === globalThis.document.body || dialog.contains(active);
  if (opener?.isConnected && lost) opener.focus?.();
}

// Make the `<dialog>` child of the host match `open`: `showModal()` or
// `close()`. `dismiss(reason)` is called for Escape, a backdrop click and
// `[data-ui-dialog-close]` buttons; the dialog stays open until `open` changes.
export function sync_dialog(root, open, dismiss) {
  const host = hostOf(root);
  host.__uiDialogWant = open;
  host.__uiDialogDismiss = dismiss;

  const dialog = host.querySelector(":scope > dialog");
  if (!dialog) return;
  listen(host, dialog, dismiss);

  if (open && !dialog.open && dialog.isConnected) {
    label(dialog, ".ui-dialog-title", "aria-labelledby");
    label(dialog, ".ui-dialog-description", "aria-describedby");
    host.__uiDialogOpener = globalThis.document.activeElement;
    dialog.showModal();
  } else if (!open && dialog.open) {
    dialog.close();
  }
}

// WINDOW EVENTS ---------------------------------------------------------------

// `toast.push` and `toast.dismiss` send these; the toaster listens for them.
export function send_window_event(name, json) {
  globalThis.dispatchEvent(new CustomEvent(name, { detail: json }));
}

export function listen_window(root, name, callback) {
  const host = hostOf(root);
  host.__uiListeners ??= new Map();
  host.__uiListeners.get(name)?.();

  const handler = (event) => {
    let detail;
    try {
      detail = JSON.parse(event.detail);
    } catch {
      return;
    }
    callback(detail, now());
  };
  globalThis.addEventListener(name, handler);
  host.__uiListeners.set(name, () =>
    globalThis.removeEventListener(name, handler),
  );
}

export function unlisten_window(root, name) {
  const host = hostOf(root);
  host.__uiListeners?.get(name)?.();
  host.__uiListeners?.delete(name);
}
