//// Data tables, TypeSafe style: 1px row rules and nothing else, uppercase
//// eyebrow headers, tabular numbers in numeric columns, and an accent rule on
//// the selected row.
////
//// ```gleam
//// table.scroll([], [
////   table.table([table.compact(), table.sticky_header()], [
////     table.head([], [
////       table.row([], [
////         table.header([], [html.text("Model")]),
////         table.header([table.numeric()], [html.text("Accuracy")]),
////       ]),
////     ]),
////     table.body([], [
////       table.row([table.selected(True)], [
////         table.cell([], [html.text("model-2")]),
////         table.cell([table.numeric()], [html.text("94.1%")]),
////       ]),
////     ]),
////   ]),
//// ])
//// ```
////
//// Density: `compact`, the default, `comfortable`. Options: `striped`,
//// `sticky_header` (inside a `scroll` container with a height).

import lustre/attribute.{type Attribute, attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A `<table>`.
pub fn table(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.table([class("ui-table"), ..attributes], children)
}

/// A scroll container for a wide or tall table. It is a focusable region so
/// keyboard users can scroll it; give it an `aria-label`.
pub fn scroll(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.div(
    [
      class("ui-table-scroll"),
      attribute.role("region"),
      attribute.tabindex(0),
      ..attributes
    ],
    children,
  )
}

pub fn caption(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.caption([class("ui-table-caption"), ..attributes], children)
}

pub fn head(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.thead(attributes, children)
}

pub fn body(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.tbody(attributes, children)
}

pub fn row(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.tr(attributes, children)
}

/// A column header: `<th scope="col">`.
pub fn header(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.th([attribute("scope", "col"), ..attributes], children)
}

/// A row header: `<th scope="row">`, styled like a cell.
pub fn row_header(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.th(
    [class("ui-table-row-header"), attribute("scope", "row"), ..attributes],
    children,
  )
}

pub fn cell(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.td(attributes, children)
}

// CELLS -----------------------------------------------------------------------

/// Right-aligned tabular numbers. Put it on the header and the cells of a
/// numeric column.
pub fn numeric() -> Attribute(msg) {
  class("ui-table-numeric")
}

// ROWS ------------------------------------------------------------------------

/// Mark the row as the selected one: an accent rule on its left edge, and
/// `aria-current` for assistive tech.
pub fn selected(is_selected: Bool) -> Attribute(msg) {
  case is_selected {
    True -> attribute.attribute("aria-current", "true")
    False -> attribute.none()
  }
}

// TABLE OPTIONS ---------------------------------------------------------------

pub fn compact() -> Attribute(msg) {
  class("ui-table-compact")
}

pub fn comfortable() -> Attribute(msg) {
  class("ui-table-comfortable")
}

/// Shade every other body row.
pub fn striped() -> Attribute(msg) {
  class("ui-table-striped")
}

/// Keep the header row in view while the `scroll` container scrolls.
pub fn sticky_header() -> Attribute(msg) {
  class("ui-table-sticky")
}
