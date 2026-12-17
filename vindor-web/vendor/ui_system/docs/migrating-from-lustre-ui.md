# Migrating from lustre_ui

ui_system is a drop-in replacement for [lustre_ui](https://github.com/lustre-labs/ui) v1.0.0-rc.1, plus the v0.6 layout, prose, tag, field and icon modules and the tabs, toggle and tooltip API from lustre_ui's main branch.

1. Replace the `lustre_ui` dependency with `ui_system`.
2. Rename imports: `lustre/ui/<module>` becomes `ui_system/<module>` (and `lustre/ui/layout/<module>` becomes `ui_system/layout/<module>`).
3. Call `ui_system.register()` once at startup, and include `priv/static/ui_system.css`.

Custom elements use the same `lustre-ui-*` tags, attributes, events and event details. The tables below list every remaining difference.

## Theme and colour (`theme`, `colour`, `role`, `ui_system`)

Target: lustre_ui v1.0.0-rc.1 `lustre/ui/theme` and `lustre/ui/colour`, plus `register()` from
lustre_ui main's `lustre/ui`. Every public name in rc.1's `theme` and `colour` exists in
`ui_system/theme` and `ui_system/colour` with the same arguments, labels, constructors and
record fields. The rows below are the places where it is still **not** a pure rename.

| lustre_ui | ui_system | Notes |
|---|---|---|
| `colour.Colour` (gleam_community_colour 1.x) | `colour.Colour` (gleam_community_colour 2.x) | Same type, newer major version. ui_system now depends on `gleam_community_colour >= 2.0.0`. |
| `colour.decoder(json)`, `colour.palette_decoder(json)`, `theme.decoder(json)` | same names and shape: `fn(Dynamic) -> Result(_, List(DecodeError))` | `DecodeError` is now `gleam/dynamic/decode.DecodeError`: gleam_stdlib 1.x removed the old one. For `json.parse` use the new `colour.scale_json_decoder()`, `colour.palette_json_decoder()`, `theme.json_decoder()`. |
| `theme.encode` JSON | `theme.encode` JSON | Different format: ui_system stores its 15-step scales. JSON written by lustre_ui does not decode. `colour.encode` / `encode_palette` keep lustre_ui's format. |
| `--lustre-ui-*` CSS variables hold `r g b` triples | they hold colours | They are aliases of ui_system's tokens. Hand-written `rgb(var(--lustre-ui-primary-solid))` must become `var(--lustre-ui-primary-solid)`. The consts (`theme.primary.solid` …) are now `"var(--lustre-ui-primary-solid)"` without `rgb()`, so code that uses them is unchanged. |
| `theme.font.body` = `var(--lustre-ui-body-heading)`, `theme.*.text_subtle` = `…-text_subtle` | point at real variables | lustre_ui bugs: those names were never defined. Fixed, so they now resolve. |
| `theme.colour.*` = triples | colours | `theme.colour.bg` used directly in a style now works (it never did in lustre_ui). |
| `theme.default()` (Radix slate/blue/plum…) | ui_system's Bluesky palette | By design: same API, ui_system look. `secondary` is the magenta accent. Radix scales are still available, unchanged, as `colour.blue()` etc. |
| `colour.default_light_palette()` / `default_dark_palette()` | ui_system's palette as lustre_ui scales | Not Radix. Dark is the light palette reversed. |
| `theme.new(id, selector)` (all-slate palette) | ui_system's default palette | No automatic dark mode, as in lustre_ui. |
| `theme.use_primary()` … sets class `primary` … | sets `ui-role-primary` … | Same effect on components and on `theme.colour.*`. `[data-scale="primary"]` still works. `use_secondary()` = `role.secondary()` = `ui-role-accent`. |
| `with_*_scale(ColourScale)` | same | A 14-slot scale is spread over 15 steps (`colour.to_scale`): `tint_strong`, `solid_subtle` and `solid_strong` aren't used, steps 700/800 and 950–1000 are blends. `solid_text` becomes the role's text-on-solid (not for `base`, whose solid is near-black ink). A dark scale's `solid_text` is ignored. |
| `with_dark_*_scale` with a dark mode but no dark palette | fills in the rest | ui_system's dark is derived (light reversed), so the first dark scale creates a dark palette from the reversed light one. |
| `with_space` / `with_radius` (`SizeScale`, rem) | same | Replaces tokens `xs`–`xl`, `2xl` (`xl_2`), `3xl` (`xl_3`). ui_system's `2xs`, `4xl`, `5xl` keep their px values. Square corners still zero everything. |
| `with_dark_palette(t, Class("dark"), p)` → `body.dark, body .dark` | `.dark` anywhere, plus `[data-ui-theme="dark"]` | Scoped themes use `:is(S, S *)` instead of nesting. `DataAttribute` values are quoted. |
| `theme.to_style` (sets `body` background, colour, fonts) | tokens only | Body styles come from the bundled `ui_system.css` (`ui.base` layer), which a ui_system app loads anyway. Headings get `--ui-font-heading` through a zero-specificity rule. |
| `colour.hsl(h, s, l)` | same | Hue ≤ 1.0 is a fraction of a turn, as in lustre_ui. Above 1.0 it is read as degrees (lustre_ui crashed). |
| `theme.default()` id | `"lustre-ui-default"` | Kept so `style[data-lustre-ui-theme=…]` selectors keep matching. |
| (v1 `lustre/ui`) `register()` | `ui_system.register()` | Same as `register_all()`. |

### Renamed ui_system names (lustre_ui's meaning won)

| Old ui_system | New ui_system | Why |
|---|---|---|
| `theme.radius(Radius) -> Attribute` | `theme.corners(Radius)` | `theme.radius` is lustre_ui's record of radius variables (`theme.radius.md`). |
| `theme.Fonts(sans:, mono:)` | `theme.Fonts(heading:, body:, code:)` | lustre_ui's type. `body` is `--ui-font-sans`, `code` is `--ui-font-mono`; `heading` is the new `--ui-font-heading`. |
| `theme.Theme(palette:, dim_base:, fonts:)` (open record) | opaque `Theme` | As in lustre_ui. Use `with_palette(t, palette)` and `with_dim_base(t, scale)` for ui_system's own scales. |
| `theme.RoleSpec`, `theme.Fixed`, `theme.BaseStep` | `palette.RoleSpec`, `palette.Fixed`, `palette.BaseStep` | Moved so `colour` can use them; `theme.RoleSpec` is an alias and `theme.role_spec` still works. |

### Added (ui_system extras)

- `role.secondary()`, `palette.lustre_name`, `palette.slot_steps`, `palette.with_scale`.
- `colour.to_scale`, `from_scale`, `to_palette`, `from_palette`, `scale_for`, `to_hex`, `from_hex`.
- Tokens `--ui-font-heading`, `--ui-radius-2xl` (24px), `--ui-radius-3xl` (32px); `token.font_heading`.
- The bundled stylesheet defines every `--lustre-ui-*` variable lustre_ui's theme does, and the
  role classes also answer to `[data-scale="…"]`.

## Components (alert, badge, breadcrumb, button, card, checkbox, divider, input, field, tag, prose, layout/*, icon)

Renaming the import (`lustre/ui/x` to `ui_system/x`, `lustre/ui/layout/x` to `ui_system/layout/x`) is enough for everything below unless the Notes column says otherwise.

### Added for lustre_ui parity

| lustre_ui | ui_system | Notes |
|---|---|---|
| `alert.primary/secondary/warning/danger/success()` | same | Set the role class (`role.primary()` …). `secondary` is our accent (magenta) role. |
| `alert.square/round/pill()` | same | Classes, not inline `--radius`; `alert.radius(…)` still wins. |
| `alert.background/border/indicator_size/padding(x:, y:)/padding_x/padding_y/radius/text/title_margin/title_weight` | same | Set the same CSS variables; our CSS declares them from its own tokens, so the inline value wins. |
| `alert.title` renders `<header>`, `alert.content` `<section>` | same | Were `<p>` and `<div>`. |
| `badge.primary/secondary/warning/danger/success()` | same | Role classes. |
| `badge.background/background_hover/border/border_hover/border_width/padding(x, y)/padding_x/padding_y/radius/text` | same | Links and buttons styled as badges now have a hover state. |
| `button.count_badge(attrs, Int)` | same | Was `(attrs, children)`. Shows "99+" above 99. |
| `button.shortcut_badge` | same | Adds `title="⌘+K"` and honours `--separator`. |
| `button.background/background_hover/border/border_hover/border_width/height/min_height/padding_x/radius/text` | same | |
| `button.button` has no `type` | same | **Changed**: it used to force `type="button"`. It now submits a surrounding form, like a plain HTML button and lustre_ui. `button.submit` stays. |
| `breadcrumb.item(attrs, children)` | same | **Changed**: an `<li>` with the attributes, holding your own `<a>`. The old "attributes go on a generated `<a>`" helper is now `breadcrumb.link`. |
| `breadcrumb.separator(attrs, el)`, `chevron/slash/dot(attrs)` | same | Explicit separator `<li>`s, hidden from screen readers. Without them the breadcrumb still draws a chevron between neighbouring items (CSS). |
| `breadcrumb.breadcrumb` attributes on the `<ol>` | same | Were on the `<nav>`. |
| `card.background/border/border_width/padding(x, y)/padding_x/padding_y/radius` | same | |
| `checkbox.background/background_hover/border/border_hover/border_width/size/padding/check_color` | same | `--background`/`--border` style the unchecked box; checked is the role colour, as in lustre_ui. |
| `divider.of(element, attrs, children)` | same | |
| `divider.colour/gap/margin/size_x/size_y` | same | `size_x` is a horizontal line's thickness, `size_y` a vertical one's (our `vertical()`). |
| `input.container([], [icon, input.input(..)])` | same | Bare icons in the container are styled; `leading`/`trailing` slots still exist. |
| v0.6 `field.field(attrs, label, input, message)`, `with_label`, `with_message`, `of` | same | `<label>` around the input; empty label or message renders nothing. |
| v0.6 `field.label_start/centre/end`, `message_start/centre/end` | same | |
| v0.6 `field.primary/greyscale/error/warning/success/info` | same | Role classes (`greyscale` = base, `error` = danger, `info` = primary); the message takes the role's ink. Mark the input itself invalid with `input.invalid(True)`. |
| v0.6 `tag.solid/soft/outline()` | same | Our default stays TypeSafe's tint with a ring. |
| v0.6 `tag.primary/greyscale/error/warning/success/info` | same | Role classes, mapped as for field. |
| v0.6 `aside.min_width(Int)` | same | **Changed** from `String`: a percentage clamped to 10–90. The old string form is `aside.min_content_width(String)`. |
| v0.6 `centre.centre(attrs, Element)`, `centre.of(el, attrs, Element)` | same | **Changed**: one child, centred on both axes (lustre_ui's meaning). `max_width` now caps the child; `inline` makes the centre `inline-flex`. |
| v0.6 `sequence.split(n)` | same | **Changed**: stacks when there are n or more children, ignores n < 3, `data-split-at` attribute; CSS covers up to 12. |
| v0.6 `*.space(gap)`, `sequence.breakpoint` | same | Set `--gap` and `--break`, as lustre_ui. |
| v0.6 `*.packed()` | same | **Changed**: no gap at all (was 4px). |
| v0.6 `icon.close`, `cross`, `colour_wheel`, `alignment_*`, `font_letter_*`, `space_even_*`, `switches_logo`, `text_align_centre`, the `*_alt` pairs (36 names) | same | Aliases generated by `dev/gen_icons.gleam` for the Radix names. |
| v0.6 `icon.size(attrs)` (the Radix "size" icon) | same | **Changed**: our CSS-size setter was `icon.size(String)`; it is now `icon.sized(String)`. `icon.size_icon` stays as an alias. |
| v0.6 `icon.xs/sm/md/lg/xl()` | same | Size to the text scale. |

### Still not drop-in

| lustre_ui | ui_system | Why |
|---|---|---|
| `badge.badge` renders `<small>` | renders `<span>` | Kept to avoid churning other modules' snapshots; use `badge.of(html.small, …)` if CSS depends on it. |
| `button.button` adds `role="button"` and `tabindex="0"` | neither | Redundant on a native `<button>`. `button.of` still adds both. |
| `card` is `<article>`, `header/content/footer` are `<header>/<main>/<footer>` | `<div>`s | Several `<main>` elements on a page are invalid HTML; `card.of(html.article, …)` if you want an article. |
| `breadcrumb.current` is a bare `<span role="link" aria-disabled>` | `<li><span aria-current="page">` | Valid list markup; screen readers still get `aria-current`. |
| `breadcrumb.ellipsis` is a `<span>` with hidden text | an `<li><button aria-label>` | It is meant to be clicked; attributes go on the button. |
| `alert.indicator` sets `role="presentation"` | `aria-hidden="true"` | Same effect for screen readers. |
| The CSS variables' defaults | our tokens | Values differ (that is the design). The variable names and setters match. |
| lustre_ui's `button.min_height` writes `--min-height` but its CSS reads `--height-min` | we read `--min-height` | So the setter works here. |
| Our renamed extras | `breadcrumb.link`, `breadcrumb.separators(Chevron/Slash/Dot)` (was `chevron/slash/dot()` attributes), `field.wired` (was `field.field` with `id:`/`help:`/`error:`/`control:`), `field.error_message` (was `field.error`), `icon.sized` (was `icon.size`), `aside.min_content_width` | Our old names clashed with lustre_ui's meaning. |

## Custom elements and tween

lustre_ui → ui_system for accordion, collapse, combobox, popover, reveal, ticker, tween
(rc.1) and tabs, toggle, tooltip (main's headless rewrite). Rename the import
(`lustre/ui/x` → `ui_system/x`, `lustre/ui/primitives/x` → `ui_system/primitives/x`).
Every custom element now has a `lustre-ui-*` tag and `pub const name`. `pub const tag`
remains as a deprecated alias.

### Same interface (drop-in)

| lustre_ui | ui_system | Notes |
|---|---|---|
| `accordion.{name, register, accordion, item, at_most_one, exactly_one, multi}` | same | `item(value:, label:, content: List(Element))`. Extras kept: `value`, `default_value`, `heading_level`, `on_change`. |
| `accordion.{padding, padding_x, padding_y, border, border_focus, border_width, text}` | same | These set `--padding-x`, `--padding-y`, `--border`, `--border-focus`, `--border-width` and `--text` on the element, as lustre_ui does. Defaults are our tokens. |
| `primitives/collapse.{name, register, collapse(attrs, trigger:, content:), expanded, duration, on_change, on_expand, on_collapse}` | `ui_system/collapse` (and the `ui_system/primitives/collapse` forwarder) | Controlled through `aria-expanded`. `change` detail is `{expanded}`, plus `expand` and `collapse` events. `duration` sets `--duration`. |
| `primitives/popover.{Anchor, name, register, popover(attrs, trigger:, content:), open, anchor, equal_width, gap, on_change, on_open, on_close}` | `ui_system/popover` (and the `ui_system/primitives/popover` forwarder) | Controlled through `aria-expanded`. `change` detail is `{open}`, plus `open` and `close` events. `gap(String)` sets `--gap`. `equal-width=""` is read by presence. |
| `combobox.{Item, name, register, combobox, option, value, placeholder, on_change}` | same | `change` detail is `{value}`. |
| `reveal.{name, register, reveal(attrs), value, duration, easing_function}` | same | Attributes `value`, `duration` and `easing-function`. |
| `ticker.{name, register, ticker, value, duration}` | same | Extra: `easing_function` / `easing` (`easing-function` attribute). |
| `tween.{Function, Kind, tween(at, from, to, using), linear … bounce, to_string, from_string}` | `ui_system/tween` | Extras: `ease(function, t)`, `all`, `to_css`. |
| `tabs.{register, view(attributes:, list:, content:), list, trigger, indicator, content, panel, value, default_value, horizontal, vertical, automatic_activation, loop, on_value_change, on_select, on_open, on_close}` and the types `TabsList`, `TabsListItem`, `TabsContent`, `TabsPanel` | same | Events: `tabs:change`, `tabs/list:select`, `tabs/panel:open` and `tabs/panel:close`, each with detail `{name}`. |
| `toggle.{register, view, group, item, Item, disabled, pressed, default_pressed, value, selected, default_selected, loop, on_press, on_selected_change}` | same | `view` is `<lustre-ui-toggle>`, whose host is the button, and it emits `toggle:press`. `group` renders `<lustre-ui-toggle-group>`. |
| `tooltip.{register, view(attrs, popover:, trigger:), popover, trigger, Popover, Trigger, Side, Alignment(Start, Centre, End), delay, offset, side, align, open, default_open, on_open_change, on_activate, on_dismiss}` | same | Events: `tooltip:change`, `tooltip/trigger:activate` and `tooltip/trigger:dismiss`. |

### Still not drop-in

| lustre_ui | ui_system | Why |
|---|---|---|
| Custom-element tags of tabs/toggle/tooltip on main (`lustre-tabs`, `lustre-tabs-trigger`, `lustre-toggle`, `lustre-tooltip-*`, …) | One element each: `lustre-ui-tabs`, `lustre-ui-toggle`, `lustre-ui-toggle-group`, `lustre-ui-tooltip` | We keep one element per widget, with triggers and panels slotted. CSS that targets main's sub-elements will not match. |
| `tabs.view` list/content attributes, `tooltip.view` popover/trigger attributes | Applied to the root element | The sub-elements don't exist. A `class` meant for the tab list lands on the root. Trigger and panel attributes still go on their own wrappers. |
| `tabs.indicator(...)` | Accepted, not rendered | The tabs always draw their own sliding indicator. |
| `toggle.item` attributes such as `toggle.disabled(True)` | Go on the slotted label span | The toggle group has no per-item disabled state yet. |
| `reveal.duration` | The time for each word or letter, not the whole text | Ours fades and lifts pieces in turn (with `stagger`), where lustre_ui typewrites the whole text over `duration` (default 5000ms). |
| `tween.tween` with `at` outside 0–1 | `at` is clamped | lustre_ui extrapolates the formulas. |
| `lustre-ui-popover:state(...)` / `lustre-ui-combobox:state(...)`, `::part(popover-content)`, `::part(accordion-trigger)` … | Our part names are `panel`, `trigger`, `content`, `chevron` and so on | Custom states are not set. Restyle through our parts or variables. |
| Combobox CSS variables `--padding-x/--padding-y/--border-width/--radius` | Not read | lustre_ui has no setters for them. Our combobox uses the field tokens. |
| `collapse` trigger that is itself a `<button>` | Works, but nests inside our button | Our trigger is a real button in the shadow root. Pass text or an icon. |
| `register()` called twice | Returns `Ok(Nil)` | lustre_ui returns `Error(ComponentAlreadyRegistered)`. |

### Renamed in ui_system (our old names)

| Old ui_system | Now | Why |
|---|---|---|
| `tag = "ui-*"` | `name = "lustre-ui-*"` (`tag` deprecated alias) | lustre_ui's interface |
| `collapse.collapse(attrs, children)` + `collapse.trigger` | `collapse(attrs, trigger:, content:)`; `trigger` removed | lustre_ui's signature |
| collapse `expanded` attribute | `aria-expanded` | lustre_ui |
| popover `content: List(Element)` / `open` attr / `gap(Int)` / `open-change` event / `default_gap` | `content: Element` / `aria-expanded` / `gap(String)` (`--gap`) / `change`+`open`+`close` / removed | lustre_ui. `on_open_change` is kept as an alias of `on_change`. |
| `accordion.item(content: Element)` | `content: List(Element)` | lustre_ui |
| `combobox.Option` | `combobox.Item` | lustre_ui |
| `reveal.reveal(attrs, text)` + `text` attribute | `reveal(attrs)` + `value(text)` | lustre_ui |
| reveal/ticker `easing` attribute | `easing-function` (`easing()` kept) | lustre_ui |
| `ui_system/motion/tween.tween(function, t)` | `ui_system/tween.ease(function, t)`; `motion/tween` is a deprecated forwarder | lustre_ui's `tween` takes `(at, from, to, using)` |
| `tooltip.Align` / `Center` / `gap` attribute / `open-change` event | `Alignment` / `Centre` / `offset` attribute (`gap(Int)` kept) / `tooltip:change` | lustre_ui main |
| tabs `change` event (bare string) | `tabs:change` with `{name}`. `on_change` is kept as an alias of `on_value_change` | lustre_ui main |
| toggle_group `change` | unchanged (list), labels can now be slotted | — |
