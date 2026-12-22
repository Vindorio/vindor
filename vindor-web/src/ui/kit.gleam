//// Small view pieces and number formatting, shared by every screen. Plain
//// functions, generic over the message type, so any module can use them.
//// The pieces are ui_system elements.

import gleam/float
import gleam/int
import gleam/list
import gleam/string
import lustre/attribute.{class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/badge as ui_badge
import ui_system/chip as ui_chip
import ui_system/meter as ui_meter
import ui_system/role
import ui_system/stat

// --- pieces -----------------------------------------------------------------

/// The top of a screen: an optional trail (breadcrumbs) above, a small
/// uppercase eyebrow, the title, and a lede under it ("" leaves it out).
pub fn page_head(
  eyebrow: String,
  title: String,
  lede: String,
  trail: List(Element(msg)),
) -> Element(msg) {
  html.header(
    [class("page-head")],
    list.append(trail, [
      case eyebrow {
        "" -> element.none()
        text -> html.p([class("page-eyebrow")], [html.text(text)])
      },
      html.h1([class("page-title")], [html.text(title)]),
      case lede {
        "" -> element.none()
        text -> html.p([class("page-lede")], [html.text(text)])
      },
    ]),
  )
}

/// A bordered panel with a head row: a small uppercase label on the left.
pub fn panel(title: String, children: List(Element(msg))) -> Element(msg) {
  panel_with(title, element.none(), children)
}

/// A panel with something on the right of its head row, such as a small
/// outline button.
pub fn panel_with(
  title: String,
  action: Element(msg),
  children: List(Element(msg)),
) -> Element(msg) {
  html.section([class("kit-panel")], [
    html.div([class("kit-panel-head")], [
      html.p([class("kit-panel-eyebrow")], [html.text(title)]),
      action,
    ]),
    html.div([class("kit-panel-body")], children),
  ])
}

/// A stat tile: what it is, the number, one line of context. A ui_system
/// stat; the context line is its footer.
pub fn tile(label: String, value: String, sub: String) -> Element(msg) {
  stat.stat([class("kit-tile")], label:, value:, footer: case sub {
    "" -> []
    _ -> [html.span([class("kit-tile-sub")], [html.text(sub)])]
  })
}

pub fn chip(text: String) -> Element(msg) {
  ui_chip.chip([], [html.text(text)])
}

/// A bar from 0 to 1 with a label before it and a note after: a ui_system
/// segmented meter (label chip, cells, percentage), then the note.
pub fn meter(label: String, value: Float, note: String) -> Element(msg) {
  let value = float.clamp(value, 0.0, 1.0)
  html.div([class("kit-meter")], [
    ui_meter.labelled([ui_meter.segments(10)], label:, value:, max: 1.0),
    html.span([class("kit-meter-note")], [html.text(note)]),
  ])
}

/// A state shown as a glyph and a word, never colour alone. `tone` is one of
/// "good", "warn", "bad", "info", "quiet". An empty glyph leaves just the word.
/// A soft ui_system badge in the tone's role.
pub fn badge(tone: String, glyph: String, word: String) -> Element(msg) {
  let tone = case tone {
    "good" -> role.success()
    "warn" -> role.warning()
    "bad" -> role.danger()
    "info" -> role.primary()
    _ -> role.base()
  }
  ui_badge.badge([ui_badge.soft(), tone], [
    case glyph {
      "" -> element.none()
      _ ->
        html.span(
          [class("kit-badge-glyph"), attribute.attribute("aria-hidden", "true")],
          [html.text(glyph)],
        )
    },
    html.text(word),
  ])
}

// --- numbers as text --------------------------------------------------------

pub fn pct(x: Float) -> String {
  int.to_string(float.round(x *. 100.0)) <> "%"
}

/// A share with one decimal: 0.0751 -> "7.5%".
pub fn pct1(x: Float) -> String {
  one_decimal(x *. 100.0) <> "%"
}

/// Two decimal places, always: 0.8 -> "0.80".
pub fn two(x: Float) -> String {
  let hundredths = float.round(float.absolute_value(x) *. 100.0)
  case x <. 0.0 && hundredths > 0 {
    True -> "-"
    False -> ""
  }
  <> int.to_string(hundredths / 100)
  <> "."
  <> string.pad_start(int.to_string(hundredths % 100), 2, "0")
}

pub fn one_decimal(x: Float) -> String {
  let tenths = float.round(float.absolute_value(x) *. 10.0)
  case x <. 0.0 && tenths > 0 {
    True -> "-"
    False -> ""
  }
  <> int.to_string(tenths / 10)
  <> "."
  <> int.to_string(tenths % 10)
}

/// 1284 -> "1,284".
pub fn thousands(n: Int) -> String {
  case n < 0, n < 1000 {
    True, _ -> "-" <> thousands(-n)
    False, True -> int.to_string(n)
    False, False ->
      thousands(n / 1000)
      <> ","
      <> string.pad_start(int.to_string(n % 1000), 3, "0")
  }
}

/// In full under 10,000, then 12.9K, then 4.2M.
pub fn compact(n: Int) -> String {
  case n < 10_000, n < 1_000_000 {
    True, _ -> thousands(n)
    False, True -> one_decimal(int.to_float(n) /. 1000.0) <> "K"
    False, False -> one_decimal(int.to_float(n) /. 1_000_000.0) <> "M"
  }
}

/// Contract dollars: "$842", "$12.9K", "$4.2M", "$1.3B".
pub fn dollars(usd: Float) -> String {
  let size = float.absolute_value(usd)
  let sign = case usd <. 0.0 {
    True -> "-"
    False -> ""
  }
  sign
  <> "$"
  <> case size <. 10_000.0, size <. 1.0e6, size <. 1.0e9 {
    True, _, _ -> thousands(float.round(size))
    _, True, _ -> one_decimal(size /. 1000.0) <> "K"
    _, _, True -> one_decimal(size /. 1.0e6) <> "M"
    _, _, _ -> one_decimal(size /. 1.0e9) <> "B"
  }
}

pub fn ms_text(ms: Int) -> String {
  case ms < 1000 {
    True -> int.to_string(ms) <> " ms"
    False -> one_decimal(int.to_float(ms) /. 1000.0) <> " s"
  }
}

pub fn bytes(n: Int) -> String {
  case n < 1024, n < 1_048_576 {
    True, _ -> int.to_string(n) <> " B"
    False, True -> int.to_string(n / 1024) <> " KB"
    False, False -> one_decimal(int.to_float(n) /. 1_048_576.0) <> " MB"
  }
}

/// 1 -> "1st", 2 -> "2nd", 11 -> "11th".
pub fn ordinal(n: Int) -> String {
  int.to_string(n)
  <> case n % 100, n % 10 {
    11, _ | 12, _ | 13, _ -> "th"
    _, 1 -> "st"
    _, 2 -> "nd"
    _, 3 -> "rd"
    _, _ -> "th"
  }
}

/// Whether a text is a name the source prints in capitals, as it prints
/// company names and pay items. Such a name is set in small capitals: the
/// same letters, easier on the eye. An identifier is not one: every word of
/// it that has letters also has a digit.
pub fn shouts(text: String) -> Bool {
  let is_letter = fn(c) { string.lowercase(c) != string.uppercase(c) }
  let is_digit = fn(c) { string.contains("0123456789", c) }
  let letters = string.to_graphemes(text) |> list.count(is_letter)
  let has_word =
    string.split(text, " ")
    |> list.any(fn(word) {
      let parts = string.to_graphemes(word)
      list.count(parts, is_letter) >= 2 && !list.any(parts, is_digit)
    })
  letters >= 4 && string.uppercase(text) == text && has_word
}
