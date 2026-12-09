// DOM side of <lustre-ui-toggle>: the host element itself is the button, so
// its role, tab stop and ARIA state live on the host, and clicks and keys are
// heard there.

const listening = new WeakSet();

export function listen(root, press) {
  const host = root?.host;
  if (!host || listening.has(host)) return;
  listening.add(host);
  host.addEventListener("click", () => press());
  host.addEventListener("keydown", (event) => {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      press();
    }
  });
}

export function sync(root, pressed, disabled) {
  const host = root?.host;
  if (!host) return;
  host.setAttribute("role", "button");
  host.setAttribute("aria-pressed", pressed ? "true" : "false");
  if (disabled) {
    host.setAttribute("aria-disabled", "true");
    host.removeAttribute("tabindex");
  } else {
    host.removeAttribute("aria-disabled");
    if (!host.hasAttribute("tabindex")) host.setAttribute("tabindex", "0");
  }
}

export function has_attribute(root, name) {
  return !!root?.host?.hasAttribute(name);
}
