# ui_system: data dashboard kit + "Lighthouse" demo dashboard

## Context
ui_system now has every lustre_ui element plus the Bluesky and TypeSafe extras (64 playground pages, 221 tests). The user wants to go further: build whole data dashboards. Two research agents found the gaps:
- No chart core and no series colours.
- The table is markup only.
- No grid or panel chrome.
- No date-range picker.
- The playground has no full-width or live-data mode.

User decisions:
- **A generic, reusable kit in `ui_system`**, plus one realistic demo dashboard on seeded sample data in the playground. No backend.
- **Charts are pure Gleam SVG view functions:** themed with tokens, server-renderable, snapshot-tested. A thin custom element adds crosshair, tooltip and keyboard behaviour on top.
- **Built by an agent team**, the same way as last time: each agent works in its own project copy, owns its files, and the coordinator merges.

## Design rules (from the dataviz skill, TypeSafe evals and Bluesky's Ozone)
- **Pick the form first.**
  - Use a stat tile or KPI row for headline numbers.
  - Use bars to compare, lines for trends, and "emphasis" (accent plus grey) when one thing matters.
  - Above 7 classes, use a table.
  - No donuts and no dual axes.
- **Colour jobs:**
  - Categorical: 8 hues in a fixed order, never cycled.
  - Sequential: one hue.
  - Diverging: grey midpoint.
  - Status: always shown with an icon and a label.
  - Text never takes a data colour.
  - **Magenta `#E551BA` is never a categorical slot.** It marks the decision (`Highlight`), and non-focused marks dim to 0.3.
- **Marks:**
  - Bars ≤24px thick, 4px rounded data end, square baseline, 2px surface gap between bars.
  - Lines 2px with round caps.
  - Dots ≥8px with a 2px surface ring.
  - Area fills about 10%.
  - Grid and axis lines are 1px solid, never dashed. The axis line goes on the left and bottom only; ticks are 11px muted tabular figures.
- **Labels:** a legend only for 2 or more series. Label the endpoint or the extreme value only. Ticks are nice numbers, compacted from 10K.
- **Interaction:**
  - A crosshair that snaps to the nearest x, with one tooltip listing every series: value first, then a short series-coloured key.
  - Hit targets ≥24px. The keyboard shows the same details as hover.
  - **Every chart has a table twin.**
- **Dashboard:**
  - One filter row above what it scopes, date range first, presets before a custom range.
  - When filters change, dim the previous render; no skeleton flash.
  - The KPI strip uses hairlines (`gap: 1px` over the border colour).
  - Ozone-style header with an "Updated 3:42 PM" stamp and a period pill.
  - Tabs and filters are kept in the URL.

## Modules (all in `src/ui_system/`)
View functions unless marked CE (custom element).

**`chart/`**
- **Core:**
  - `data`: `Series`, `Point(x, y: Option)` where `None` marks a gap, `Ink { Slot(n) | Highlight | Context | Status }`, UTC Int seconds.
  - `scale`: linear, log, band, time, plus nice ticks (1/2/5×10^k) and time ticks.
  - `path`: line, monotone curve, gaps, area, bars with a rounded data end.
  - `measure`: estimates text width.
  - `axis`, `legend` (HTML), `annotate` (threshold lines, the diagonal, endpoint labels).
  - `figure`: `<figure>` + `role=img` + an `aria-label` summary + a `<details>` table twin.
  - `describe`: writes the summary text.
  - `hit`: hit map and nearest-x lookup.
- **Chart types:** `line_chart`, `area_chart`, `bar_chart` (grouped or stacked, vertical or horizontal), `histogram`, `scatter_chart` (at most 3 series, enforced), `heatmap`, `calendar`, `bar_list` (HTML grid), `stacked_rows` (Ozone queue aging), `small_multiples`.
- **Builder API**, like `code_block`: `line_chart.new(series) |> line_chart.y_format(f) |> line_chart.view(attrs)`.
- **Sizing:** each chart renders at a fixed width and height (default 640×240), so snapshots stay deterministic, and scales with CSS. The `ui-chart` CE reports the real width so apps can re-render at actual pixels.
- **Colour:** set through classes (`.ui-chart-s1 { --_c: var(--ui-series-1) }`), never SVG presentation attributes, so `var()` theming works, including inside shadow DOM.
- **`interactive` (CE `ui-chart`):** slots in the static SVG, takes a hit-map property, and draws the crosshair and tooltip. The tooltip is placed with `internal/overlay_position.compute` using a virtual anchor `Rect`. Keyboard ←/→/Home/End steps through x. It also has the table toggle and a ResizeObserver (`internal/chart_dom.ffi.mjs`).

**Dashboard parts**
- `format`: thousands, compact, currency, percent, signed percent, duration, date, time, axis dates, relative time. The date maths are pure (`internal/civil.gleam`, Hinnant's algorithm, explicit offset).
- `grid`: 12 columns with `span(n)` and `span_at(Md|Lg, n)`; `auto_fit(min)` for KPI grids.
- `panel`: eyebrow, title, actions slot, "Updated" stamp, and `State { Ready | Loading | Stale | Empty | Failed(retry) }`.
- `kpi_strip`, plus `stat` extensions: `period("vs prev 7d")`, `dot(ink)`, proportional figures for hero numbers.
- `skeleton`; `dialog.sheet()` (side drawer).
- `data_table`: column definitions, plus pure `sort`, `paginate`, `toggle_row`, `toggle_all` and `to_csv`. The app owns the state. Markup has `aria-sort`, a tri-state select-all, a pager and a sticky header.
- `filter_bar`; `date_range` (CE: presets plus a calendar popover with the APG grid keyboard pattern); `multi_select` (CE: combobox internals plus chips).

**Theme**
- `theme/oklab.gleam`: OKLab and OKLCH, colour-vision simulation (Machado et al. 2009 matrices, from the paper), ΔE.
- 8-hue `SeriesPalette` with separate light and dark values, ALF-derived, excluding magenta. `--ui-series-1..8` are emitted per mode in `to_css`.
- Sequential `--ui-seq-1..9` (primary 100–900, which already flips in dark), diverging `--ui-div-*` (danger → grey → primary), `--ui-status-good/warning/serious/critical`, and chart chrome `--ui-chart-grid/axis/tick/tooltip-*`.
- **Validation tests**, mirroring the dataviz validator:
  - Lightness band 0.43–0.78 in light, 0.48–0.70 in dark; chroma ≥ 0.10.
  - Adjacent pairs ΔE ≥ 8 under protan/deutan simulation; normal-vision ΔE ≥ 15.
  - The first 3 slots pass when every pair is compared (backs the scatter cap).
  - Marks ≥3:1 against the surface, or the slot is flagged as needing direct labels.
- `dev/palette_search.gleam` finds an ordering that passes in both modes.

## Playground (coordinator-owned: `dev/playground.gleam`, `story.gleam`, `dom.ffi.mjs`, `assets/playground.css`)
- New `Charts` and `Dashboards` groups. Dashboard stories render full width (`.pg-page-wide`), with controls in a right-hand drawer and the code pane collapsed. No change to the `Story` type, so the 63 existing stories stay untouched.
- **Live data:** FFI `dom.every(ms)` and `dom.now_seconds()`. A `Tick` runs (every 5s or more) only on a dashboard route while its `live` control is on. `$tick` and `$now` are injected like `$mode`.
- **Chart widths:** `ui-chart` resize events → `story.Set("$w:<panel>", px)`.
- **URL state:** `#/demo-dashboard?range=30d&tab=decisions` is parsed into story values; allowlisted keys are written back with `history.replaceState`.

## Demo: "Lighthouse: labeler ops"
A fictional atproto labeler whose typed decision model, Arbiter, labels posts. It combines Bluesky engagement metrics with TypeSafe decision metrics.

**Sample data:** `dev/playground/sample/feed_ops.gleam`. Seeded Park–Miller random numbers (exact on JS and Erlang). 180 days of hourly data with weekly seasonality, a launch step, an incident spike and noise.

**Page:**
- **Header:** H1, "Updated" stamp, and Overview / Decisions / Engagement tabs (in the URL).
- **Filter bar:** date range, model (v3 vs v2), question types (multi-select), and a live switch.
- **KPI strip (6 tiles):** posts scanned, labels applied, auto-decided %, median confidence, appeals overturned (inverted), p95 latency (inverted).

**Panels (12 columns):**

| Panel | Chart | Span |
|---|---|---|
| Decisions per day by outcome | stacked bars | 8 |
| Confidence distribution; bins ≥0.8 in the accent, plus a threshold line | histogram | 4 |
| Accuracy by question type | bar list | 4 |
| Calibration: v3 accent vs v2 grey, plus a diagonal | scatter | 4 |
| Latency p50/p90/p99 with endpoint labels | lines | 4 |
| Engagement: likes, reposts, follows | lines or areas | 6 |
| Review-queue aging | stacked rows | 6 |
| Reports by hour × weekday | heatmap | 6 |
| Labels per question type | small multiples | 6 |
| Recent decisions: sort, page, select, CSV export | data table | 12 |

- **Row detail:** clicking a row opens `dialog.sheet()`, showing the existing post card plus `probability` and `confidence`.
- **Panel states:** a drawer control shows ready / stale / empty / error.

## Agent team (copies in the scratchpad under `agents/dv_*/`; stories in `dev/playground/stories/dv_*.gleam`; shared `BRIEF.md` updated with chart rules)
1. **Wave 0, `dv_core`** (one agent; merged first; about 1,800 lines): theme/oklab plus the palette and tokens, `format`, `internal/civil`, the chart core modules, and `line_chart` as the reference chart.
   - **Gate:** the palette tests pass, scale/tick/format tests pass, line-chart snapshots exist, and I've checked in the browser that the tokens switch with the theme.
2. **Wave 1, six agents in parallel**, plus the coordinator doing the playground changes:
   - `dv_bars`: bar_chart, histogram, bar_list, stacked_rows.
   - `dv_xy`: area, scatter, heatmap, calendar, small multiples.
   - `dv_interact`: the `ui-chart` CE and chart_dom FFI.
   - `dv_table`: data_table and skeleton.
   - `dv_filters`: date_range, multi_select, filter_bar.
   - `dv_panels`: grid, panel, kpi_strip, stat extensions, `dialog.sheet`.
3. **Wave 2, `dv_demo`:** the sample-data generator, `dev/playground/dashboard/*`, and the dashboard story.
   - **Gate:** golden totals for seed 42, every chart has a table twin, and magenta appears only on decision marks.

## tsk (first execution step)
1. Write `docs/prd/data-dashboard.md` with this plan.
2. Create two epics on thread `ui-system`, in project `ui_system`, both left **open**:
   - "ui_system: chart core + chart types", with steps for wave 0, dv_bars, dv_xy and dv_interact.
   - "ui_system: dashboard parts + Lighthouse demo", with steps for dv_table, dv_filters, dv_panels, the playground changes and dv_demo.
   - Order: the second epic waits on the first (`--after`).

## Risks
- **Label widths are estimates.** Mitigations: tabular digits, slack, HTML bar lists, full text in `<title>`.
- **Time zones:** everything is UTC Int seconds; only the playground FFI reads the clock.
- **Square-corner mode:** the bar end radius is path geometry, so charts take a `radius` option (fed from `$radius`).
- **Performance:** about 4.3K points per series are downsampled to min/max per pixel column; nearest-x lookup uses binary search; tables are paginated.
- **Palette:** no ordering of the 8 hues may pass in both modes. Fallback: re-step the lightness of individual hues and record the worst ΔE.

## Verification
- `make check`: tests (maths, palette gates, SVG snapshots, simulate tests, story snapshots), the CSS bundle check, and formatting.
- **In the browser** (`make dev`, `#/demo-dashboard`):
  - Light, dim and dark × rounded and square, at 1440, 1024 and 390px.
  - Keyboard only: filters → chart → table → drawer.
  - DevTools protanopia and deuteranopia emulation.
  - Live mode running for a minute.
  - URL state surviving a reload.
- Every page in the playground renders with no console errors (same JS sweep as last time).
