//// The frame every screen sits in, in the look of ui_system's playground: a
//// thin bar across the top, a column of section links down the left, and the
//// screen itself in the main column. Plain view helpers, generic over the
//// message type; the rules are in `css/shell.css`.

import gleam/list
import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// The whole frame: the bar, the sections, the screen. `attributes` go on
/// the outer element (the theme, a class saying where you are).
pub fn view(
  attributes: List(Attribute(msg)),
  header header: List(Element(msg)),
  sidebar sidebar: List(Element(msg)),
  main main: List(Element(msg)),
) -> Element(msg) {
  html.div([class("shell"), ..attributes], [
    html.header([class("shell-header")], header),
    html.nav(
      [class("shell-sidebar"), attribute.aria_label("Sections")],
      sidebar,
    ),
    html.main([class("shell-main")], main),
  ])
}

/// A group of section links under a small uppercase label. `attributes` go
/// on the group, so a stylesheet can tell one group from another.
pub fn group(
  attributes: List(Attribute(msg)),
  label: String,
  links: List(Element(msg)),
) -> Element(msg) {
  html.section([class("shell-group"), ..attributes], [
    html.h2([class("shell-group-label")], [html.text(label)]),
    html.ul([], list.map(links, fn(link) { html.li([], [link]) })),
  ])
}

/// A section link; the current one is marked `aria-current="page"`.
/// `attributes` go on the link (`target`, a class).
pub fn link(
  attributes: List(Attribute(msg)),
  href: String,
  text: String,
  current current: Bool,
) -> Element(msg) {
  html.a(
    [
      class("shell-link"),
      attribute.href(href),
      case current {
        True -> attribute.aria_current("page")
        False -> attribute.none()
      },
      ..attributes
    ],
    [html.text(text)],
  )
}
