//// Icons drawn inside the disclosure widgets' shadow DOM.

import lustre/attribute.{type Attribute, attribute}
import lustre/element.{type Element}
import lustre/element/svg

/// Radix's chevron-down, 15×15, in `currentColor`. Hidden from assistive
/// technology: the state it shows is already in `aria-expanded`.
pub fn chevron(attributes: List(Attribute(msg))) -> Element(msg) {
  svg.svg(
    [
      attribute("viewBox", "0 0 15 15"),
      attribute("width", "15"),
      attribute("height", "15"),
      attribute("fill", "none"),
      attribute("aria-hidden", "true"),
      attribute("focusable", "false"),
      ..attributes
    ],
    [
      svg.path([
        attribute("fill", "currentColor"),
        attribute("fill-rule", "evenodd"),
        attribute("clip-rule", "evenodd"),
        attribute(
          "d",
          "M3.135 6.158a.5.5 0 0 1 .707-.023L7.5 9.565l3.658-3.43a.5.5 0 0 1 .684.73l-4 3.75a.5.5 0 0 1-.684 0l-4-3.75a.5.5 0 0 1-.023-.707Z",
        ),
      ]),
    ],
  )
}
