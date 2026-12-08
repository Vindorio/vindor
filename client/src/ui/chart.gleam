//// Charts, drawn as SVG by hand. Each is a plain function, generic over the
//// message type. The rules they follow:
////
//// - One series, one colour (`--chart-series`, ui_system's primary-500;
////   stats.css sets it and the other chart tokens). Text stays in ink, grid
////   lines in the border token.
//// - Columns are at most 24 units wide, rounded at the data end, square at
////   the baseline, and never fill their slot.
//// - Every mark has a hit area as wide as its slot. Hovering or tabbing to
////   it shows the value at once; no message round trip, it is all CSS.
//// - Only the largest column is labelled; the axis and the tooltip carry
////   the rest, and the page keeps a table of the same values.

import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import lustre/attribute.{class}
import lustre/element.{type Element}
import lustre/element/html
import ui/kit

const svg_ns = "http://www.w3.org/2000/svg"

// Geometry, in SVG units. The drawing is 560 wide, about the width of a
// figure card, so its text is close to its stated size.
const width = 560.0

const height = 300.0

const left = 48.0

const right = 12.0

const top = 30.0

const bottom = 52.0

fn el(
  tag: String,
  attrs: List(#(String, String)),
  children: List(Element(msg)),
) -> Element(msg) {
  element.namespaced(
    svg_ns,
    tag,
    list.map(attrs, fn(a) { attribute.attribute(a.0, a.1) }),
    children,
  )
}

fn label(attrs: List(#(String, String)), content: String) -> Element(msg) {
  el("text", attrs, [html.text(content)])
}

fn f(x: Float) -> String {
  float.to_string(float.to_precision(x, 2))
}

// --- scales -----------------------------------------------------------------

pub type Axis {
  Axis(low: Float, high: Float, ticks: List(Float))
}

/// 1, 2 or 5 times a power of ten: the step that gives about four ticks.
fn nice_step(span: Float) -> Float {
  let raw = float.max(span, 1.0e-9) /. 4.0
  let assert Ok(ln) = float.logarithm(raw)
  let assert Ok(ln10) = float.logarithm(10.0)
  let assert Ok(magnitude) = float.power(10.0, float.floor(ln /. ln10))
  let ratio = raw /. magnitude
  magnitude
  *. case ratio <=. 1.0, ratio <=. 2.0, ratio <=. 5.0 {
    True, _, _ -> 1.0
    _, True, _ -> 2.0
    _, _, True -> 5.0
    _, _, _ -> 10.0
  }
}

/// An axis that covers `low` to `high` and ends on round numbers.
pub fn axis(low: Float, high: Float) -> Axis {
  let high = case high <=. low {
    True -> low +. 1.0
    False -> high
  }
  let step = nice_step(high -. low)
  let first = float.floor(low /. step +. 1.0e-9)
  let last = float.ceiling(high /. step -. 1.0e-9)
  let count = float.round(last -. first)
  let ticks =
    int.range(from: count, to: -1, with: [], run: fn(acc, i) {
      [{ first +. int.to_float(i) } *. step, ..acc]
    })
  Axis(low: first *. step, high: last *. step, ticks:)
}

fn y_of(a: Axis, value: Float) -> Float {
  let base = height -. bottom
  base -. { value -. a.low } /. { a.high -. a.low } *. { base -. top }
}

fn grid(a: Axis, tick: fn(Float) -> String) -> List(Element(msg)) {
  list.flat_map(a.ticks, fn(value) {
    let y = f(y_of(a, value))
    [
      el(
        "line",
        [
          #("class", "grid"),
          #("x1", f(left)),
          #("x2", f(width -. right)),
          #("y1", y),
          #("y2", y),
        ],
        [],
      ),
      label(
        [
          #("class", "tick"),
          #("x", f(left -. 8.0)),
          #("y", y),
          #("text-anchor", "end"),
          #("dominant-baseline", "middle"),
        ],
        tick(value),
      ),
    ]
  })
}

fn titles(x_label: String, y_label: String) -> List(Element(msg)) {
  [
    label([#("class", "axis-title"), #("x", "0"), #("y", "12")], y_label),
    label(
      [
        #("class", "axis-title"),
        #("x", f(left +. { width -. left -. right } /. 2.0)),
        #("y", f(height -. 8.0)),
        #("text-anchor", "middle"),
      ],
      x_label,
    ),
  ]
}

/// The tooltip for one mark: a strong first line, then quieter ones. It sits
/// above `anchor_y`, kept inside the drawing.
fn tip(center: Float, anchor_y: Float, strong: String, soft: List(String)) {
  tip_in(width, center, anchor_y, strong, soft)
}

/// The same, kept inside a drawing `limit` units wide.
fn tip_in(
  limit: Float,
  center: Float,
  anchor_y: Float,
  strong: String,
  soft: List(String),
) {
  let chars =
    list.fold(soft, int.to_float(string.length(strong)) *. 8.4, fn(widest, s) {
      float.max(widest, int.to_float(string.length(s)) *. 6.3)
    })
  let w = chars +. 22.0
  let h = 28.0 +. int.to_float(list.length(soft)) *. 15.0
  let x =
    float.clamp(center -. w /. 2.0, 2.0, float.max(2.0, limit -. w -. 2.0))
  let y = float.max(2.0, anchor_y -. h -. 10.0)
  el("g", [#("class", "tip"), #("aria-hidden", "true")], [
    el(
      "rect",
      [
        #("class", "tip-box"),
        #("x", f(x)),
        #("y", f(y)),
        #("width", f(w)),
        #("height", f(h)),
        #("rx", "6"),
      ],
      [],
    ),
    label(
      [#("class", "tip-strong"), #("x", f(x +. 11.0)), #("y", f(y +. 19.0))],
      strong,
    ),
    ..list.index_map(soft, fn(line, i) {
      label(
        [
          #("class", "tip-soft"),
          #("x", f(x +. 11.0)),
          #("y", f(y +. 34.0 +. int.to_float(i) *. 15.0)),
        ],
        line,
      )
    })
  ])
}

/// The hover and focus target for one slot, with its tooltip inside.
fn hot(x: Float, slot: Float, name: String, tooltip: Element(msg)) {
  hot_in(x, slot, top, height -. bottom -. top, name, tooltip)
}

fn hot_in(
  x: Float,
  slot: Float,
  y: Float,
  tall: Float,
  name: String,
  tooltip: Element(msg),
) {
  el("g", [#("class", "hot"), #("tabindex", "0"), #("aria-label", name)], [
    el(
      "rect",
      [
        #("class", "hit"),
        #("x", f(x)),
        #("y", f(y)),
        #("width", f(slot)),
        #("height", f(tall)),
        #("rx", "4"),
      ],
      [],
    ),
    tooltip,
  ])
}

fn frame(describe: String, children: List(Element(msg))) -> Element(msg) {
  html.div([class("plot")], [
    el(
      "svg",
      [
        #("viewBox", "0 0 " <> f(width) <> " " <> f(height)),
        #("role", "img"),
        #("aria-label", describe),
      ],
      children,
    ),
  ])
}

/// Which x labels to print: all of them while they fit, then every second.
fn keep_label(index: Int, slot: Float, longest: Int) -> Bool {
  let needed = int.to_float(longest) *. 6.6 +. 8.0
  case needed <=. slot {
    True -> True
    False -> index % { float.truncate(needed /. slot) + 1 } == 0
  }
}

// --- columns ----------------------------------------------------------------

/// One column per label, in the order given. `expected`, when it has one
/// value per column, is drawn as a tick across each column.
pub fn columns(
  bars bars: List(#(String, Float)),
  expected expected: List(Float),
  x_label x_label: String,
  y_label y_label: String,
  tick tick: fn(Float) -> String,
  value value: fn(Float) -> String,
  describe describe: String,
) -> Element(msg) {
  let n = list.length(bars)
  let slot = { width -. left -. right } /. int.to_float(int.max(n, 1))
  let bar = float.min(24.0, slot -. 2.0)
  let peak =
    list.fold(
      list.append(list.map(bars, fn(b) { b.1 }), expected),
      0.0,
      float.max,
    )
  let a = axis(0.0, peak)
  let base = height -. bottom
  let longest =
    list.fold(bars, 0, fn(top, b) { int.max(top, string.length(b.0)) })
  let has_expected = list.length(expected) == n && n > 0
  let expect_at = fn(i: Int) {
    case has_expected {
      True -> list.drop(expected, i) |> list.first |> option.from_result
      False -> None
    }
  }

  let marks =
    list.index_map(bars, fn(b, i) {
      let center = left +. { int.to_float(i) +. 0.5 } *. slot
      let x = center -. bar /. 2.0
      let cap = y_of(a, b.1)
      let r = float.min(4.0, base -. cap)
      let path = case b.1 >. 0.0 {
        True ->
          "M"
          <> f(x)
          <> ","
          <> f(base)
          <> " V"
          <> f(cap +. r)
          <> " Q"
          <> f(x)
          <> ","
          <> f(cap)
          <> " "
          <> f(x +. r)
          <> ","
          <> f(cap)
          <> " H"
          <> f(x +. bar -. r)
          <> " Q"
          <> f(x +. bar)
          <> ","
          <> f(cap)
          <> " "
          <> f(x +. bar)
          <> ","
          <> f(cap +. r)
          <> " V"
          <> f(base)
          <> " Z"
        False -> ""
      }
      let column = el("path", [#("class", "colmark"), #("d", path)], [])
      let x_tick = case keep_label(i, slot, longest) {
        True ->
          label(
            [
              #("class", "tick"),
              #("x", f(center)),
              #("y", f(base +. 16.0)),
              #("text-anchor", "middle"),
            ],
            b.0,
          )
        False -> element.none()
      }
      let peak_label = case b.1 == peak && peak >. 0.0 {
        True ->
          label(
            [
              #("class", "direct"),
              #("x", f(center)),
              #("y", f(cap -. 7.0)),
              #("text-anchor", "middle"),
            ],
            value(b.1),
          )
        False -> element.none()
      }
      // The tick, over a wider line in the surface colour: a 2px ring that
      // keeps it apart from the column it crosses.
      let expected_tick = case expect_at(i) {
        Some(e) -> {
          let at = [
            #("x1", f(center -. bar /. 2.0 -. 3.0)),
            #("x2", f(center +. bar /. 2.0 +. 3.0)),
            #("y1", f(y_of(a, e))),
            #("y2", f(y_of(a, e))),
          ]
          el("g", [], [
            el("line", [#("class", "expect-ring"), ..at], []),
            el("line", [#("class", "expect"), ..at], []),
          ])
        }
        None -> element.none()
      }
      el("g", [], [column, expected_tick, x_tick, peak_label])
    })

  let hots =
    list.index_map(bars, fn(b, i) {
      let center = left +. { int.to_float(i) +. 0.5 } *. slot
      let soft = case expect_at(i) {
        Some(e) -> [x_label <> ": " <> b.0, "Expected " <> value(e)]
        None -> [x_label <> ": " <> b.0]
      }
      hot(
        left +. int.to_float(i) *. slot,
        slot,
        x_label <> " " <> b.0 <> ": " <> value(b.1),
        tip(center, float.min(y_of(a, b.1), base -. 20.0), value(b.1), soft),
      )
    })

  frame(
    describe,
    list.flatten([grid(a, tick), titles(x_label, y_label), marks, hots]),
  )
}

// --- bands ------------------------------------------------------------------

/// A middle value with the range around it.
pub type Band {
  Band(label: String, low: Float, mid: Float, high: Float, detail: String)
}

/// One band per label: a thin bar from `low` to `high` and a dot at `mid`.
/// The y axis does not start at zero: these are positions, not lengths.
pub fn bands(
  rows rows: List(Band),
  reference reference: Option(#(Float, String)),
  x_label x_label: String,
  y_label y_label: String,
  tick tick: fn(Float) -> String,
  value value: fn(Float) -> String,
  describe describe: String,
) -> Element(msg) {
  let n = list.length(rows)
  let slot = { width -. left -. right } /. int.to_float(int.max(n, 1))
  let lows = list.map(rows, fn(r) { r.low })
  let highs = list.map(rows, fn(r) { r.high })
  let extra = case reference {
    Some(#(at, _)) -> [at]
    None -> []
  }
  let lowest = list.fold(list.append(lows, extra), 1.0e308, float.min)
  let highest = list.fold(list.append(highs, extra), -1.0e308, float.max)
  // Shares and counts read better from zero when zero is close.
  let lowest = case lowest >. 0.0 && lowest <. { highest -. lowest } *. 0.6 {
    True -> 0.0
    False -> lowest
  }
  let a = axis(lowest, highest)
  let base = height -. bottom
  let longest =
    list.fold(rows, 0, fn(top, r) { int.max(top, string.length(r.label)) })

  let reference_line = case reference {
    Some(#(at, name)) -> [
      el(
        "line",
        [
          #("class", "ref"),
          #("x1", f(left)),
          #("x2", f(width -. right)),
          #("y1", f(y_of(a, at))),
          #("y2", f(y_of(a, at))),
        ],
        [],
      ),
      label(
        [
          #("class", "ref-label"),
          #("x", f(width -. right)),
          #("y", f(y_of(a, at) -. 6.0)),
          #("text-anchor", "end"),
        ],
        name,
      ),
    ]
    None -> []
  }

  let marks =
    list.index_map(rows, fn(r, i) {
      let center = left +. { int.to_float(i) +. 0.5 } *. slot
      let y_high = y_of(a, r.high)
      let y_low = y_of(a, r.low)
      el("g", [], [
        el(
          "rect",
          [
            #("class", "band"),
            #("x", f(center -. 5.0)),
            #("y", f(y_high)),
            #("width", "10"),
            #("height", f(float.max(y_low -. y_high, 1.0))),
            #("rx", "5"),
          ],
          [],
        ),
        el(
          "circle",
          [
            #("class", "dot"),
            #("cx", f(center)),
            #("cy", f(y_of(a, r.mid))),
            #("r", "5"),
          ],
          [],
        ),
        case keep_label(i, slot, longest) {
          True ->
            label(
              [
                #("class", "tick"),
                #("x", f(center)),
                #("y", f(base +. 16.0)),
                #("text-anchor", "middle"),
              ],
              r.label,
            )
          False -> element.none()
        },
      ])
    })

  let hots =
    list.index_map(rows, fn(r, i) {
      let center = left +. { int.to_float(i) +. 0.5 } *. slot
      hot(
        left +. int.to_float(i) *. slot,
        slot,
        x_label
          <> " "
          <> r.label
          <> ": median "
          <> value(r.mid)
          <> ", middle half "
          <> value(r.low)
          <> " to "
          <> value(r.high)
          <> ", "
          <> r.detail,
        tip(center, y_of(a, r.high), value(r.mid), [
          "Middle half " <> value(r.low) <> " to " <> value(r.high),
          x_label <> ": " <> r.label <> " · " <> r.detail,
        ]),
      )
    })

  frame(
    describe,
    list.flatten([
      grid(a, tick),
      titles(x_label, y_label),
      reference_line,
      marks,
      hots,
    ]),
  )
}

// --- horizontal bars --------------------------------------------------------

/// One row per name: the name, a bar from the left, the value at its end.
/// Plain HTML, so long names wrap instead of being cut.
pub fn bars(
  rows rows: List(#(String, Float)),
  value value: fn(Float) -> String,
) -> Element(msg) {
  let peak = list.fold(rows, 0.0, fn(top, r) { float.max(top, r.1) })
  html.div(
    [class("hbars")],
    list.map(rows, fn(r) {
      let share = case peak >. 0.0 {
        True -> float.clamp(r.1 /. peak, 0.0, 1.0)
        False -> 0.0
      }
      html.div([class("hbar")], [
        html.span(
          [
            attribute.classes([#("hbar-name", True), #("caps", kit.shouts(r.0))]),
          ],
          [html.text(r.0)],
        ),
        html.span([class("hbar-track")], [
          html.span(
            [
              class("hbar-fill"),
              attribute.style(
                "width",
                float.to_string(float.to_precision(share *. 100.0, 2)) <> "%",
              ),
            ],
            [],
          ),
        ]),
        html.span([class("hbar-value")], [html.text(value(r.1))]),
      ])
    }),
  )
}

// --- steps: one running total per small chart -------------------------------

pub type Step {
  /// The running total from this day on. `at` is YYYY-MM-DD.
  Step(at: String, value: Float)
}

pub type Line {
  Line(label: String, href: String, detail: String, points: List(Step))
}

/// Days since 1970-01-01, to place dates along an axis.
fn day_number(iso: String) -> Result(Int, Nil) {
  case string.split(string.slice(iso, 0, 10), "-") |> list.map(int.parse) {
    [Ok(year), Ok(month), Ok(day)] -> {
      let y = case month <= 2 {
        True -> year - 1
        False -> year
      }
      let era = y / 400
      let year_of_era = y - era * 400
      let day_of_year = { 153 * { { month + 9 } % 12 } + 2 } / 5 + day - 1
      let day_of_era =
        year_of_era * 365 + year_of_era / 4 - year_of_era / 100 + day_of_year
      Ok(era * 146_097 + day_of_era - 719_468)
    }
    _ -> Error(Nil)
  }
}

const step_width = 300.0

const step_height = 150.0

const step_pad = 10.0

const step_top = 30.0

const step_bottom = 24.0

/// One small chart per line, each with its own scales: a running total that
/// steps on the day it changes. The first and last values are labelled.
pub fn steps(
  lines lines: List(Line),
  value value: fn(Float) -> String,
) -> Element(msg) {
  html.div(
    [class("multiples")],
    list.map(lines, fn(line) { step(line, value) }),
  )
}

fn step(line: Line, value: fn(Float) -> String) -> Element(msg) {
  let points =
    list.filter_map(line.points, fn(p) {
      use day <- result.try(day_number(p.at))
      Ok(#(day, p))
    })
  let days = list.map(points, fn(p) { p.0 })
  let values = list.map(points, fn(p) { { p.1 }.value })
  let first_day = list.fold(days, 1_000_000_000, int.min)
  let last_day = list.fold(days, -1_000_000_000, int.max)
  let span = int.to_float(int.max(last_day - first_day, 1))
  let low = list.fold(values, 0.0, float.min)
  let high = list.fold(values, 0.0, float.max)
  let range = case high -. low >. 0.0 {
    True -> high -. low
    False -> 1.0
  }
  let base = step_height -. step_bottom
  let x = fn(day: Int) {
    step_pad
    +. int.to_float(day - first_day)
    /. span
    *. { step_width -. 2.0 *. step_pad }
  }
  let y = fn(v: Float) { base -. { v -. low } /. range *. { base -. step_top } }

  let path = case points {
    [] -> ""
    [#(day, p), ..rest] ->
      list.fold(rest, "M" <> f(x(day)) <> "," <> f(y(p.value)), fn(d, next) {
        d <> " H" <> f(x(next.0)) <> " V" <> f(y({ next.1 }.value))
      })
  }
  let wash = case path {
    "" -> ""
    _ -> path <> " V" <> f(y(0.0)) <> " H" <> f(x(first_day)) <> " Z"
  }
  let ends = case list.first(points), list.last(points) {
    Ok(first), Ok(last) -> [
      label(
        [
          #("class", "direct"),
          #("x", f(step_pad)),
          // Under the line, inside the wash, so it never sits on a rising
          // line; above when the line runs along the bottom.
          #(
            "y",
            f(case y({ first.1 }.value) +. 16.0 <. base -. 2.0 {
              True -> y({ first.1 }.value) +. 16.0
              False -> float.max(12.0, y({ first.1 }.value) -. 8.0)
            }),
          ),
        ],
        value({ first.1 }.value),
      ),
      case first == last {
        True -> element.none()
        False ->
          label(
            [
              #("class", "direct"),
              #("x", f(step_width -. step_pad)),
              #("y", f(float.max(12.0, y({ last.1 }.value) -. 9.0))),
              #("text-anchor", "end"),
            ],
            value({ last.1 }.value),
          )
      },
      el(
        "circle",
        [
          #("class", "dot"),
          #("cx", f(x(last.0))),
          #("cy", f(y({ last.1 }.value))),
          #("r", "4"),
        ],
        [],
      ),
      label(
        [#("class", "tick"), #("x", f(step_pad)), #("y", f(step_height -. 6.0))],
        { first.1 }.at,
      ),
      case first == last {
        True -> element.none()
        False ->
          label(
            [
              #("class", "tick"),
              #("x", f(step_width -. step_pad)),
              #("y", f(step_height -. 6.0)),
              #("text-anchor", "end"),
            ],
            { last.1 }.at,
          )
      },
    ]
    _, _ -> []
  }

  // One hover zone per change, reaching half way to its neighbours.
  let xs = list.map(points, fn(p) { x(p.0) })
  let hots =
    list.index_map(points, fn(point, i) {
      let here = x(point.0)
      let left_edge = case i {
        0 -> 0.0
        _ ->
          case list.drop(xs, i - 1) {
            [before, ..] -> { before +. here } /. 2.0
            [] -> 0.0
          }
      }
      let right_edge = case list.drop(xs, i + 1) {
        [after, ..] -> { after +. here } /. 2.0
        [] -> step_width
      }
      let change = case i {
        0 -> []
        _ ->
          case list.drop(values, i - 1) {
            [before, ..] -> {
              let delta = { point.1 }.value -. before
              [
                case delta <. 0.0 {
                  True -> "−" <> value(0.0 -. delta)
                  False -> "+" <> value(delta)
                },
              ]
            }
            [] -> []
          }
      }
      hot_in(
        left_edge,
        float.max(right_edge -. left_edge, 1.0),
        step_top -. 6.0,
        base -. step_top +. 6.0,
        { point.1 }.at <> ": " <> value({ point.1 }.value),
        tip_in(
          step_width,
          here,
          y({ point.1 }.value),
          value({ point.1 }.value),
          [{ point.1 }.at, ..change],
        ),
      )
    })

  html.div([class("multiple")], [
    html.div([class("multiple-head")], [
      case line.href {
        "" -> html.span([class("multiple-name")], [html.text(line.label)])
        href ->
          html.a(
            [
              class("multiple-name"),
              attribute.href(href),
              attribute.target("_blank"),
              attribute.rel("noopener"),
            ],
            [html.text(line.label)],
          )
      },
      html.span([class("multiple-detail")], [html.text(line.detail)]),
    ]),
    el(
      "svg",
      [
        #("viewBox", "0 0 " <> f(step_width) <> " " <> f(step_height)),
        #("role", "img"),
        #("aria-label", line.label <> ": " <> line.detail),
      ],
      list.flatten([
        [
          el(
            "line",
            [
              #("class", "grid"),
              #("x1", f(step_pad)),
              #("x2", f(step_width -. step_pad)),
              #("y1", f(y(0.0))),
              #("y2", f(y(0.0))),
            ],
            [],
          ),
          el("path", [#("class", "wash"), #("d", wash)], []),
          el("path", [#("class", "stepline"), #("d", path)], []),
        ],
        ends,
        hots,
      ]),
    ),
  ])
}

// --- links --------------------------------------------------------------------

pub type Flow {
  Flow(from: String, to: String, value: Float, detail: String)
}

const link_width = 1040.0

/// Where the two columns of bars stand.
const link_left = 400.0

const link_right = 632.0

const link_bar = 8.0

/// The height all the bands share, and the space between two companies.
const link_room = 300.0

const link_gap = 18.0

const link_top = 34.0

/// The names on one side in drawing order with the total each carries.
fn stack(names: List(String), flows: List(Flow), side: fn(Flow) -> String) {
  list.map(names, fn(name) {
    #(
      name,
      list.fold(flows, 0.0, fn(total, flow) {
        case side(flow) == name {
          True -> total +. flow.value
          False -> total
        }
      }),
    )
  })
}

/// The top of each name's bar, given the bars above it.
fn tops(stacked: List(#(String, Float)), scale: Float) {
  list.fold(stacked, #([], link_top), fn(acc, entry) {
    #([#(entry.0, acc.1), ..acc.0], acc.1 +. entry.1 *. scale +. link_gap)
  }).0
}

fn position(names: List(String), name: String) -> Int {
  list.index_fold(names, 0, fn(found, candidate, i) {
    case candidate == name {
      True -> i
      False -> found
    }
  })
}

/// A name cut to what fits beside a bar; the tooltip and table have it whole.
fn fitted(name: String) -> String {
  case string.length(name) > 44 {
    True -> string.trim_end(string.slice(name, 0, 43)) <> "…"
    False -> name
  }
}

/// Two columns of companies joined by bands as thick as their values. Left
/// names are ordered by total; right names follow the left name they are
/// tied to most, so few bands cross.
pub fn links(
  rows rows: List(Flow),
  from_label from_label: String,
  to_label to_label: String,
  value value: fn(Float) -> String,
  describe describe: String,
) -> Element(msg) {
  let flows = list.filter(rows, fn(flow) { flow.value >. 0.0 })
  let total = list.fold(flows, 0.0, fn(sum, flow) { sum +. flow.value })
  let by_total = fn(stacked: List(#(String, Float))) {
    list.sort(stacked, fn(a, b) { float.compare(b.1, a.1) })
  }
  let left =
    stack(list.unique(list.map(flows, fn(l) { l.from })), flows, fn(l) {
      l.from
    })
    |> by_total
  let left_names = list.map(left, fn(entry) { entry.0 })
  // A right name sits beside the left name that sends it the most.
  let home = fn(name: String) {
    list.filter(flows, fn(l) { l.to == name })
    |> list.sort(fn(a, b) { float.compare(b.value, a.value) })
    |> list.first
    |> result.map(fn(l) { position(left_names, l.from) })
    |> result.unwrap(0)
  }
  let right =
    stack(list.unique(list.map(flows, fn(l) { l.to })), flows, fn(l) { l.to })
    |> list.sort(fn(a, b) {
      case int.compare(home(a.0), home(b.0)) {
        order.Eq -> float.compare(b.1, a.1)
        other -> other
      }
    })
  let right_names = list.map(right, fn(entry) { entry.0 })
  let most = int.max(list.length(left), list.length(right))
  let scale = case total >. 0.0 {
    True -> link_room /. total
    False -> 0.0
  }
  let tall =
    link_top
    +. link_room
    +. link_gap
    *. int.to_float(int.max(most - 1, 0))
    +. 10.0
  let left_tops = tops(left, scale)
  let right_tops = tops(right, scale)
  let top_of = fn(found: List(#(String, Float)), name: String) {
    list.key_find(found, name) |> result.unwrap(link_top)
  }

  // Each band takes the next slice of its two bars, in an order that keeps
  // bands from one bar from crossing each other.
  let ordered =
    list.sort(flows, fn(a, b) {
      case
        int.compare(position(left_names, a.from), position(left_names, b.from))
      {
        order.Eq ->
          int.compare(position(right_names, a.to), position(right_names, b.to))
        other -> other
      }
    })
  let placed =
    list.fold(ordered, #([], dict.new(), dict.new()), fn(acc, flow) {
      let #(done, used_left, used_right) = acc
      let thick = flow.value *. scale
      let a =
        top_of(left_tops, flow.from)
        +. { dict.get(used_left, flow.from) |> result.unwrap(0.0) }
      let b =
        top_of(right_tops, flow.to)
        +. { dict.get(used_right, flow.to) |> result.unwrap(0.0) }
      #(
        [#(flow, a, b, thick), ..done],
        dict.upsert(used_left, flow.from, fn(was) {
          option.unwrap(was, 0.0) +. thick
        }),
        dict.upsert(used_right, flow.to, fn(was) {
          option.unwrap(was, 0.0) +. thick
        }),
      )
    }).0
    |> list.reverse
  let x0 = link_left +. link_bar
  let x1 = link_right
  let mid = { x0 +. x1 } /. 2.0
  let band = fn(a: Float, b: Float, thick: Float) {
    string.join(
      [
        "M",
        f(x0),
        f(a),
        "C",
        f(mid),
        f(a),
        f(mid),
        f(b),
        f(x1),
        f(b),
        "L",
        f(x1),
        f(b +. thick),
        "C",
        f(mid),
        f(b +. thick),
        f(mid),
        f(a +. thick),
        f(x0),
        f(a +. thick),
        "Z",
      ],
      " ",
    )
  }
  let bar = fn(x: Float, entry: #(String, Float), found) {
    el(
      "rect",
      [
        #("class", "node"),
        #("x", f(x)),
        #("y", f(top_of(found, entry.0))),
        #("width", f(link_bar)),
        #("height", f(float.max(entry.1 *. scale, 1.0))),
        #("rx", "2"),
      ],
      [],
    )
  }
  let name = fn(x: Float, anchor: String, entry: #(String, Float), found) {
    el(
      "text",
      [
        #("class", "node-name"),
        #("x", f(x)),
        #("y", f(top_of(found, entry.0) +. entry.1 *. scale /. 2.0 +. 4.0)),
        #("text-anchor", anchor),
      ],
      case anchor {
        "end" -> [
          el("tspan", [#("class", "node-value")], [
            html.text(value(entry.1) <> "  "),
          ]),
          html.text(fitted(entry.0)),
        ]
        _ -> [
          html.text(fitted(entry.0)),
          el("tspan", [#("class", "node-value")], [
            html.text("  " <> value(entry.1)),
          ]),
        ]
      },
    )
  }
  html.div([class("plot links")], [
    el(
      "svg",
      [
        #("viewBox", "0 0 " <> f(link_width) <> " " <> f(tall)),
        #("role", "img"),
        #("aria-label", describe),
      ],
      list.flatten([
        [
          label(
            [
              #("class", "axis-title"),
              #("x", f(x0)),
              #("y", "14"),
              #("text-anchor", "end"),
            ],
            from_label,
          ),
          label(
            [#("class", "axis-title"), #("x", f(x1)), #("y", "14")],
            to_label,
          ),
        ],
        list.map(placed, fn(p) {
          el("path", [#("class", "ribbon"), #("d", band(p.1, p.2, p.3))], [])
        }),
        list.map(left, fn(entry) { bar(link_left, entry, left_tops) }),
        list.map(right, fn(entry) { bar(link_right, entry, right_tops) }),
        list.map(left, fn(entry) {
          name(link_left -. 10.0, "end", entry, left_tops)
        }),
        list.map(right, fn(entry) {
          name(link_right +. link_bar +. 10.0, "start", entry, right_tops)
        }),
        // The hover layer sits on top, so no band hides another's tooltip.
        list.map(placed, fn(p) {
          let #(flow, a, b, thick) = p
          el(
            "g",
            [
              #("class", "hot"),
              #("tabindex", "0"),
              #(
                "aria-label",
                flow.from <> " to " <> flow.to <> ": " <> value(flow.value),
              ),
            ],
            [
              el(
                "path",
                [
                  #("class", "ribbon-hit"),
                  #("d", band(a, b, float.max(thick, 6.0))),
                ],
                [],
              ),
              tip_in(
                link_width,
                mid,
                float.max({ a +. b } /. 2.0, 96.0),
                value(flow.value),
                [flow.from, "to " <> flow.to, flow.detail],
              ),
            ],
          )
        }),
      ]),
    ),
  ])
}
