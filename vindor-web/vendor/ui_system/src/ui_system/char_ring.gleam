//// The Bluesky composer's character counter: a small ring that fills
//// clockwise as the text approaches its limit, turns the warning colour in
//// the last 10%, and past the limit becomes a solid danger pie with the
//// overflow beside it.
////
//// ```gleam
//// char_ring.char_ring([], count: string.length(draft), limit: 300)
//// ```
////
//// The fill uses the role's solid colour (`ui_system/role`), so
//// `role.accent()` on the ring or an ancestor recolours it. Sizes: `small`,
//// `medium` (default, 30px).

import gleam/int
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg
import ui_system/internal/data_format

/// Where the count sits relative to its limit.
pub type State {
  /// Below the last 10% of the limit.
  Normal
  /// In the last 10%: still allowed, but close.
  Warning
  /// Past the limit.
  Over
}

/// The state for a count, as the ring shows it.
pub fn state(count count: Int, limit limit: Int) -> State {
  case count > limit {
    True -> Over
    False ->
      case count * 10 >= limit * 9 && count > 0 {
        True -> Warning
        False -> Normal
      }
  }
}

/// How full the ring is, from 0 to 1.
pub fn progress(count count: Int, limit limit: Int) -> Float {
  data_format.ratio(int.to_float(count), int.to_float(limit))
  |> data_format.unit
}

/// A character counter for `count` characters out of `limit`. It is a
/// `role="img"` whose label reads "280 of 300 characters".
pub fn char_ring(
  attributes: List(Attribute(msg)),
  count count: Int,
  limit limit: Int,
) -> Element(msg) {
  let state = state(count:, limit:)
  let label =
    int.to_string(count) <> " of " <> int.to_string(limit) <> " characters"
  let #(state_class, label) = case state {
    Normal -> #("ui-char-ring", label)
    Warning -> #("ui-char-ring ui-char-ring-warning", label)
    Over -> #(
      "ui-char-ring ui-char-ring-over",
      label <> ", " <> int.to_string(count - limit) <> " over",
    )
  }
  html.span(
    [
      class(state_class),
      attribute.role("img"),
      attribute.aria_label(label),
      ..attributes
    ],
    [
      svg.svg(
        [
          class("ui-char-ring-svg"),
          attribute("viewBox", "0 0 30 30"),
          attribute("aria-hidden", "true"),
          attribute("focusable", "false"),
        ],
        case state {
          Over -> [
            svg.circle([
              class("ui-char-ring-pie"),
              attribute("cx", "15"),
              attribute("cy", "15"),
              attribute("r", "15"),
            ]),
          ]
          _ -> [
            svg.circle([
              class("ui-char-ring-track"),
              attribute("cx", "15"),
              attribute("cy", "15"),
              attribute("r", "13.5"),
            ]),
            fill(progress(count:, limit:)),
          ]
        },
      ),
      case state {
        Over ->
          html.span([class("ui-char-ring-count")], [
            html.text("−" <> int.to_string(count - limit)),
          ])
        _ -> element.none()
      },
    ],
  )
}

fn fill(progress: Float) -> Element(msg) {
  case progress <=. 0.0 {
    True -> element.none()
    False ->
      svg.circle([
        class("ui-char-ring-fill"),
        attribute("cx", "15"),
        attribute("cy", "15"),
        attribute("r", "13.5"),
        attribute("pathLength", "100"),
        attribute(
          "stroke-dasharray",
          data_format.number(progress *. 100.0) <> " 100",
        ),
        attribute("transform", "rotate(-90 15 15)"),
      ])
  }
}

// SIZES -----------------------------------------------------------------------

/// 20px, for dense toolbars.
pub fn small() -> Attribute(msg) {
  class("ui-char-ring-small")
}

/// 30px: Bluesky's composer size, and the default.
pub fn medium() -> Attribute(msg) {
  class("ui-char-ring-medium")
}
