# ui_system

A Gleam + [Lustre](https://hexdocs.pm/lustre) component library with every element of
[lustre-labs/ui](https://github.com/lustre-labs/ui), restyled in one design language:

- **From Bluesky:** the palette and its slate-blue greys, light, dim and dark themes made by
  reversing that palette, Inter, the button and input ergonomics, dialogs, toasts and the
  character ring.
- **From TypeSafe AI:** 1px borders instead of shadows and a magenta accent reserved for "the
  decision". Also visible focus rings, eyebrows, segmented and confidence meters, and schema
  display.
- **From atproto.com:** the code-block chrome.

The plan and the design rationale are in [`docs/prd/ui-system.md`](docs/prd/ui-system.md).

## Playground

```sh
make dev        # http://localhost:1234
```

Every element has a page with live controls, the Gleam code for the current settings, and an
event log. The header switches the theme (light, dim or dark), the corners (rounded or square)
and the preview backdrop.

## Using it

1. Serve `priv/static/ui_system.css`. It holds the tokens and every component's styles, in
   cascade layers.
2. Call `ui_system.register_all()` once in the browser before rendering the interactive widgets.
3. Build views with the element modules:

```gleam
import ui_system/button
import ui_system/role

button.button([button.outline(), button.small(), role.danger()], [html.text("Delete")])
```

To switch modes, put `theme.mode(theme.Dark)` on `<html>` or on any element. To get square
corners, use `theme.radius(theme.Square)`. Without a mode, the page follows
`prefers-color-scheme`.

## Development

```sh
make test       # gleam test: snapshots (birdie), widget simulations, WCAG contrast checks
make css        # rebuild priv/static/ui_system.css after editing a .css file
make check      # what CI runs
gleam run -m birdie   # review snapshot changes
```

Each component's CSS lives next to its module (`src/ui_system/button.css`). `dev/build_css.gleam`
generates the token layer from `theme.to_css` and bundles everything else. Commit the bundle:
CI fails if it is stale.

ui_system is a drop-in replacement for lustre_ui: see `docs/migrating-from-lustre-ui.md`.

## Credits and licence

Apache-2.0 (see `LICENSE`). Third-party notices are in `NOTICE`: Bluesky's colour scales (MIT), Radix Icons and Radix Colors (MIT) and lustre_ui (MIT), whose API ui_system follows.

The design borrows ideas from Bluesky and TypeSafe. ui_system is an independent project, not affiliated with or endorsed by Bluesky Social PBC, TypeSafe or Lustre Labs.
