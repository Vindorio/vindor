//// Loading indicators: Bluesky's spinner (an open ring that turns once every
//// 500ms) and a thin progress bar, determinate or not. Both take the role's
//// solid colour; set a role on them or an ancestor.
////
//// ```gleam
//// spinner.spinner([spinner.large(), role.base()])
////
//// spinner.progress([attribute.aria_label("Uploading")], 0.4)
//// spinner.indeterminate([attribute.aria_label("Loading feed")])
//// ```
////
//// The spinner is a `role="status"` that reads "Loading"; pass
//// `spinner.label("…")` to say what is loading. The bars are
//// `role="progressbar"`; give them an `aria-label`.

import gleam/float
import gleam/int
import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg

// SPINNER ---------------------------------------------------------------------

/// A spinning ring, `role="status"`. 20px by default.
pub fn spinner(attributes: List(Attribute(msg))) -> Element(msg) {
  html.span([class("ui-spinner"), attribute.role("status"), ..attributes], [
    html.span([class("ui-visually-hidden")], [html.text("Loading")]),
    svg.svg(
      [
        attribute("viewBox", "0 0 24 24"),
        attribute("fill", "none"),
        attribute("aria-hidden", "true"),
        attribute("focusable", "false"),
      ],
      [
        svg.path([
          attribute("d", "M12 2a10 10 0 1 0 10 10"),
          attribute("stroke", "currentColor"),
          attribute("stroke-width", "2.5"),
          attribute("stroke-linecap", "round"),
        ]),
      ],
    ),
  ])
}

/// What is loading, for screen readers, in place of "Loading" (an
/// `aria-label`).
pub fn label(text: String) -> Attribute(msg) {
  attribute.aria_label(text)
}

/// 12px.
pub fn tiny() -> Attribute(msg) {
  class("ui-spinner-tiny")
}

/// 16px.
pub fn small() -> Attribute(msg) {
  class("ui-spinner-small")
}

/// 20px, the default.
pub fn medium() -> Attribute(msg) {
  class("ui-spinner-medium")
}

/// 28px.
pub fn large() -> Attribute(msg) {
  class("ui-spinner-large")
}

/// 40px, for a page or panel that is loading.
pub fn xlarge() -> Attribute(msg) {
  class("ui-spinner-xlarge")
}

/// Use the surrounding text colour instead of the role's, e.g. inside a
/// button.
pub fn inherit() -> Attribute(msg) {
  class("ui-spinner-inherit")
}

// PROGRESS --------------------------------------------------------------------

/// A determinate bar, `value` from 0.0 to 1.0.
pub fn progress(
  attributes: List(Attribute(msg)),
  value: Float,
) -> Element(msg) {
  let value = float.clamp(value, 0.0, 1.0)
  let percent = float.round(value *. 100.0)
  html.div(
    [
      class("ui-progress"),
      attribute.role("progressbar"),
      attribute.aria_valuemin("0"),
      attribute.aria_valuemax("100"),
      attribute.aria_valuenow(int.to_string(percent)),
      ..attributes
    ],
    [
      html.div(
        [
          class("ui-progress-fill"),
          attribute.style("--_value", float.to_string(value)),
        ],
        [],
      ),
    ],
  )
}

/// A bar for work of unknown length: a shimmer sweeps across it.
pub fn indeterminate(attributes: List(Attribute(msg))) -> Element(msg) {
  html.div(
    [
      class("ui-progress"),
      class("ui-progress-indeterminate"),
      attribute.role("progressbar"),
      attribute.aria_valuemin("0"),
      attribute.aria_valuemax("100"),
      ..attributes
    ],
    [html.div([class("ui-progress-fill")], [])],
  )
}

/// A 2px bar.
pub fn thin() -> Attribute(msg) {
  class("ui-progress-thin")
}

/// An 8px bar.
pub fn thick() -> Attribute(msg) {
  class("ui-progress-thick")
}
