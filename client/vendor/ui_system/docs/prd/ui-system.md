# ui_system: one design system with every lustre_ui element, plus an interactive playground

## Context
`~/github/_gleam/ui_system` is a fresh `gleam new` project. The goal is a Gleam/Lustre component library with every element in lustre-labs/ui. It is restyled with one design language taken from Bluesky/atproto and TypeSafe AI. A local playground lets the user try each element live.

User decisions:
- **Own package.** Reimplement the components; no dependency on lustre_ui.
- **Light, dim and dark themes.**
- **The playground is a local Lustre dev app.**

Research findings:
- **lustre_ui.** 1.0.0-rc.1 is the latest styled version, but it is pinned to lustre 4. Main is a headless rewrite on lustre 5.7. We copy rc.1's API shape and main's compound-element and accessibility patterns. Current versions are lustre 5.8.0 and lustre_dev_tools 2.4.0.
- **Bluesky ALF.** Palette and token values come from the `@bsky.app/alf` package.
- **TypeSafe AI.** Values come from docs.typesafe.ai and the evals.typesafe.ai `viewer.css`. The old Typesafe Inc. now redirects to Akka, so it was not used.

## Design language (the synthesis)
| Take from | What |
|---|---|
| Bluesky | 13-step scales: primary `#006AFF` and slate-blue-tinted greys. **Dark and dim are made by reversing the palette** (step 500 stays fixed); dim reverses a lower-contrast base whose background is `#151D28`. Inter; ×1.25 type scale from 15px; line heights 1.15/1.3/1.5; spacing 2–40px; buttons as colour × variant × size × shape, where hover is one step darker; inputs tint on focus; admonitions colour only the border and icon; 100ms state motion and 300ms overlays |
| TypeSafe | Borders instead of shadows. One accent, magenta `#E551BA`, reserved for "the decision": the selected item, the winner, confidence. Visible 2px focus ring with a 2px offset, which fixes Bluesky's missing focus styles. Uppercase 11px eyebrows, inverted ink chips, `color-mix()` tints, segmented and confidence meters, mono type pills with left-rule nesting, `prefers-reduced-motion` |
| atproto.com | Code block chrome: tab strip, copy pill shown on hover, highlighted lines. JetBrains Mono for code |
| New knob | `data-ui-radius="rounded|square"`: rounded is the Bluesky look (default), square the TypeSafe look. Switchable live |

**Roles:**
- `base`: greys.
- `primary`: blue.
- `accent`: magenta.
- `success`, `warning`, `danger`.

**Token layers.** Components use only layers 2 and 3:
1. Raw scales (`--ui-primary-500`).
2. Semantic tokens (`--ui-page/surface/ink/ink-2/muted/border/focus/accent`).
3. Role aliases set by `.ui-role-*` (`--ui-role-solid/-solid-hover/-on-solid/-soft/-border/-tint`).

`on_solid` is picked by contrast. White on success `#09B35E` is about 2.8:1, which fails AA, so the contrast test sets that pair.

## Layout
```
gleam.toml   target="javascript"; lustre >=5.8, gleam_json; dev: lustre_dev_tools >=2.4, birdie, simplifile
             [tools.lustre.dev] watch=["dev","priv"]   (the dev server watches only src/ and assets/ by default)
             [tools.lustre.html] stylesheets=/ui_system.css, /playground.css
src/ui_system.gleam                 register_all(): registers every custom element, idempotent
src/ui_system/theme.gleam (+ theme/palette, theme/token, theme/contrast)
src/ui_system/<element>.gleam + <element>.css (co-located)
src/ui_system/layout/{stack,cluster,sequence,aside,centre,box,group}.gleam
src/ui_system/<widget>/{root,item,trigger,panel}.gleam   compound custom elements (ui- prefix)
src/ui_system/internal/{dom,keyboard,roving,position}.gleam + .ffi.mjs
src/ui_system/motion/tween.gleam
priv/static/ui_system.css          generated bundle, committed
dev/build_css.gleam                builds theme.css from theme.to_css and wraps each partial in @layer reset,tokens,primitives,components,utilities; --check flag for CI
dev/gen_icons.gleam                Radix SVGs -> src/ui_system/icon/radix.gleam (generated once, committed)
dev/playground.gleam + dev/playground/{app,story,controls,code,toolbar}.gleam + stories/<group>/<element>.gleam
assets/playground.css, assets/fonts/, assets/ui_system.css -> ../priv/static/ui_system.css
Makefile     make dev = css watch + `gleam run -m lustre/dev start playground`
```

**Component types:**
- **Plain view functions:** stateless, server-renderable, snapshot-tested. They follow rc.1's API: `button.button(attrs, children)` and `button.of(html.a, …)`, with variant attributes such as `button.solid()`, `button.small()` and `button.pill()`.
- **Custom elements:** collapse, accordion, tabs, toggle/toggle-group, tooltip, popover, combobox, reveal, ticker, plus the beyond-lustre_ui widgets: menu, dialog and toast.
  - They work controlled (`value`) and uncontrolled (`default_value`).
  - Shared state goes through `effect.provide`/`effect.subscribe`; the old `on_context_change` is deprecated.
  - Children are slotted light DOM; internals are styled with `::part`.
  - Keyboard handling follows the WAI-ARIA Authoring Practices.
  - Positioning uses the native Popover API plus a small FFI for flip and shift. No vendored floating-ui.

**Playground:**
- A hash-routed Lustre SPA.
- Sidebar groups: Foundations, Layout, Actions, Forms, Feedback, Disclosure, Overlays, Data display, Motion, Demos.
- Each element has a `Story` record: controls, defaults, a `render(values)` function and a `code(values)` function, which shows the Gleam code for the current settings.
- Each story page has a preview, controls, code and an event log.
- The toolbar switches theme (light/dim/dark), radius mode and preview background.
- Extra pages: Foundations (swatches with live contrast ratios), Kitchen sink, and Demos (a Bluesky-style post card and a TypeSafe confidence widget).
- The controls are built from the library's own components once M2 lands.

**Testing:**
- **Snapshots:** birdie snapshots of `element.to_string` for each variant, and of each story's code snippet.
- **Widgets:** `lustre/dev/simulate` tests for keyboard and state.
- **Pure tests:** palette reversal is an involution; tween endpoints.
- **WCAG contrast:** 3 themes × 6 roles; text ≥4.5:1; focus ring and input borders ≥3:1.
- **CI:** add node 22, then run `gleam test`, `gleam run -m build_css -- --check` and `gleam format --check src test dev`.

## Milestones (each one can be shown in the playground)
| # | Contents | Sessions | Done when |
|---|---|---|---|
| M0 Foundations | deps, CI, theme/palette/token/contrast, build_css, playground shell, toolbar, Foundations pages | 1–1.5 | `make dev` runs; theme and radius switch live; contrast test passes; CI green |
| M1 Static elements | layout ×7, prose, divider, card, badge, tag, button (all variants and badges), icon set, alert, breadcrumb | 2 | each has a story, controls, code and snapshots; Kitchen sink v1 |
| M2 Forms | input + adornments, field, checkbox (+indeterminate); playground controls switched to the library's own components | 1–1.5 | focus tint and error states look right in all 3 themes |
| M3 Disclosure | dom/keyboard/roving helpers, collapse, accordion, tabs (animated indicator), toggle + group | 2 | keyboard behaviour passes simulate tests and a manual check; controlled and uncontrolled both work |
| M4 Overlays + motion | position FFI, popover (12 placements), tooltip, combobox, tween, ticker, reveal | 2 | flip at viewport edges; Escape returns focus; reduced motion respected. **All lustre_ui elements done** |
| M5 Beyond: interaction | switch, dialog/prompt, menu, toast | 1.5–2 | focus trap and restore; toasts announced |
| M6 Beyond: data + demos | char-count ring, segmented and confidence meters, eyebrow, type pills, code block; post card and confidence demos | 2 | demos built only from library parts |

## tsk tracking (first step of execution)
1. Write the PRD: `docs/prd/ui-system.md`, holding this plan.
2. Create three epics on thread `ui-system` in project `ui_system`, ordered with `--after`. Each milestone is a step. All three stay **open**, since the user picks what goes on deck:
   - "ui_system: foundations + static elements in playground" (M0–M2)
   - "ui_system: interactive lustre_ui parity" (M3–M4)
   - "ui_system: beyond lustre_ui (Bluesky/TypeSafe extras + demos)" (M5–M6)
3. Commit messages mention the task ids. The repo has no commits yet; ask before the first commit and push.

## Risks to check first, in M0
- Whether the root package's `priv/` reaches `build/dev/javascript`. The symlink in `assets/` is the fallback; also confirm that `watch=["priv"]` triggers a reload.
- Module names in `dev/` must not clash with `src/`. Confirm that `gleam format` and `gleam check` cover `dev/`.
- Lustre adopts styles into shadow roots. This is why the CSS ships as one bundle (no `@import` chain) and widget internals are styled with `::part`.
- `effect.subscribe` does nothing if called before the provider exists, so re-subscribe on connect.

## Verification
- `make dev`, then open `http://localhost:1234`. Visit every sidebar entry, change each control, switch light/dim/dark and rounded/square, and check that the code pane updates.
- Use only the keyboard on accordion, tabs, toggle group, combobox, menu and dialog.
- Run `gleam test`: snapshots, simulate tests and contrast checks.
- Run `gleam run -m build_css -- --check`.
- Run `gleam format --check src test dev`.
- Screenshot each milestone's pages in Chrome (claude-in-chrome) in all 3 themes.
