//// A story is one page of the playground: an element, the controls that
//// change it, and the Gleam code that produces what is on screen.

import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import lustre/element.{type Element}

/// What a preview can send back to the playground.
pub type Event {
  /// Write a line to the event log.
  Log(String)
  /// Change a control's value, so controlled widgets can update their story.
  Set(key: String, value: String)
}

pub type Control {
  /// A choice between a few options, shown as a segmented row.
  Select(key: String, label: String, options: List(String))
  Check(key: String, label: String)
  Text(key: String, label: String)
  Range(key: String, label: String, min: Int, max: Int, step: Int)
}

pub type Group {
  Foundations
  Layout
  Actions
  Forms
  Feedback
  Disclosure
  Overlays
  DataDisplay
  Motion
  Demos
}

pub const groups = [
  Foundations,
  Layout,
  Actions,
  Forms,
  Feedback,
  Disclosure,
  Overlays,
  DataDisplay,
  Motion,
  Demos,
]

pub fn group_name(group: Group) -> String {
  case group {
    Foundations -> "Foundations"
    Layout -> "Layout"
    Actions -> "Actions"
    Forms -> "Forms"
    Feedback -> "Feedback"
    Disclosure -> "Disclosure"
    Overlays -> "Overlays"
    DataDisplay -> "Data display"
    Motion -> "Motion"
    Demos -> "Demos"
  }
}

pub type Values =
  Dict(String, String)

pub type Story {
  Story(
    id: String,
    title: String,
    group: Group,
    summary: String,
    /// Where the element comes from: "lustre_ui", "Bluesky", "TypeSafe"…
    origin: String,
    controls: List(#(Control, String)),
    render: fn(Values) -> Element(Event),
    code: fn(Values) -> String,
  )
}

pub fn control_key(control: Control) -> String {
  control.key
}

pub fn defaults(story: Story) -> Values {
  story.controls
  |> list.map(fn(pair) { #(control_key(pair.0), pair.1) })
  |> dict.from_list
}

// READING VALUES --------------------------------------------------------------

/// The playground also passes `$mode` (light, dim, dark) and `$radius`
/// (rounded, square) to every story.
pub fn get(values: Values, key: String) -> String {
  dict.get(values, key) |> result.unwrap("")
}

pub fn is(values: Values, key: String) -> Bool {
  get(values, key) == "true"
}

pub fn int(values: Values, key: String) -> Int {
  get(values, key) |> int.parse |> result.unwrap(0)
}

pub fn select(key: String, label: String, options: List(String)) {
  let default = list.first(options) |> result.unwrap("")
  #(Select(key, label, options), default)
}

pub fn select_default(
  key: String,
  label: String,
  options: List(String),
  default: String,
) {
  #(Select(key, label, options), default)
}

pub fn check(key: String, label: String, default: Bool) {
  #(Check(key, label), case default {
    True -> "true"
    False -> "false"
  })
}

pub fn text(key: String, label: String, default: String) {
  #(Text(key, label), default)
}

pub fn range(key: String, label: String, min: Int, max: Int, default: Int) {
  #(Range(key, label, min, max, 1), int.to_string(default))
}

// CODE HELPERS ----------------------------------------------------------------

/// `module.fn()` for a chosen option, or nothing when the option is the
/// default (so snippets stay short).
pub fn call(module: String, value: String, default: String) -> List(String) {
  case value == default || value == "" {
    True -> []
    False -> [module <> "." <> string.replace(value, "-", "_") <> "()"]
  }
}

pub fn when(condition: Bool, line: String) -> List(String) {
  case condition {
    True -> [line]
    False -> []
  }
}

/// Format an attribute list the way `gleam format` would for short lists.
pub fn attrs(items: List(String)) -> String {
  case items {
    [] -> "[]"
    _ -> {
      let flat = "[" <> string.join(items, ", ") <> "]"
      case string.length(flat) > 56 {
        False -> flat
        True -> "[\n    " <> string.join(items, ",\n    ") <> ",\n  ]"
      }
    }
  }
}

pub fn quote(text: String) -> String {
  "\"" <> string.replace(text, "\"", "\\\"") <> "\""
}
