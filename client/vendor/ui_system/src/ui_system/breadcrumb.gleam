//// Breadcrumbs: where the page sits in the site's hierarchy. A `<nav>` with
//// an accessible name holds an ordered list of items; the last one is the
//// current page (`aria-current="page"`).
////
//// The shape is lustre_ui's: each `item` is an `<li>` holding whatever you
//// put in it (usually a link), and you can place a `separator` (`chevron`,
//// `slash`, `dot` or your own) between items. Leave them out and a chevron
//// is drawn between neighbouring items for you; `separators` picks another
//// automatic glyph. Separators are hidden from screen readers.
////
//// ```gleam
//// breadcrumb.breadcrumb([breadcrumb.separators(breadcrumb.Slash)], [
////   breadcrumb.link([attribute.href("/")], [html.text("Home")]),
////   breadcrumb.ellipsis([event.on_click(UserExpandedCrumbs)], "Show 3 more"),
////   breadcrumb.item([], [html.a([attribute.href("/docs")], [html.text("Docs")])]),
////   breadcrumb.current([], [html.text("Breadcrumb")]),
//// ])
//// ```

import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/icon

/// A `<nav aria-label="Breadcrumb">` around an `<ol>` of the items. The
/// attributes go on the `<ol>`, as in lustre_ui.
pub fn breadcrumb(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  labelled("Breadcrumb", attributes, children)
}

/// A breadcrumb with your own accessible name for the `<nav>`, for pages
/// with more than one, or in another language.
pub fn labelled(
  label: String,
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.nav([attribute.aria_label(label)], [
    html.ol([class("ui-breadcrumb"), ..attributes], children),
  ])
}

// ITEMS -----------------------------------------------------------------------

/// A step on the way: an `<li>` holding the children, usually an `<a>`. The
/// attributes go on the `<li>`, as in lustre_ui.
pub fn item(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.li([class("ui-breadcrumb-item"), ..attributes], children)
}

/// A step that is a link: an `<li>` holding an `<a>` in the breadcrumb's
/// link style. The attributes go on the `<a>`, so pass its `href` here.
pub fn link(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  item([], [html.a([class("ui-breadcrumb-link"), ..attributes], children)])
}

/// The page you are on: plain text with `aria-current="page"`. Put it last.
/// The attributes go on the text's `<span>`.
pub fn current(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  item([], [
    html.span(
      [
        class("ui-breadcrumb-current"),
        attribute.aria_current("page"),
        ..attributes
      ],
      children,
    ),
  ])
}

/// Stands for items left out of a long trail. It is a button: give it an
/// `on_click` that shows the hidden items (or opens a menu of them). `label`
/// is its accessible name, such as "Show 3 more".
pub fn ellipsis(
  attributes: List(Attribute(msg)),
  label: String,
) -> Element(msg) {
  item([], [
    html.button(
      [
        class("ui-breadcrumb-ellipsis"),
        attribute.type_("button"),
        attribute.aria_label(label),
        ..attributes
      ],
      [icon.dots_horizontal([])],
    ),
  ])
}

// SEPARATORS ------------------------------------------------------------------

/// A separator between two items, drawing `content` (an icon or a
/// character). It is presentational and hidden from screen readers. Items
/// that have one between them get no automatic separator.
pub fn separator(
  attributes: List(Attribute(msg)),
  content: Element(msg),
) -> Element(msg) {
  html.li(
    [
      class("ui-breadcrumb-separator"),
      attribute.role("presentation"),
      attribute.aria_hidden(True),
      ..attributes
    ],
    [content],
  )
}

/// A chevron separator: ›
pub fn chevron(attributes: List(Attribute(msg))) -> Element(msg) {
  separator(attributes, icon.chevron_right([]))
}

/// A slash separator: /
pub fn slash(attributes: List(Attribute(msg))) -> Element(msg) {
  separator(attributes, icon.slash([]))
}

/// A dot separator: ·
pub fn dot(attributes: List(Attribute(msg))) -> Element(msg) {
  separator(attributes, icon.dot_filled([]))
}

/// The glyph drawn automatically between neighbouring items.
pub type Separator {
  Chevron
  Slash
  Dot
}

/// Pick the glyph drawn between items that have no `separator` between
/// them. `Chevron` is the default.
pub fn separators(kind: Separator) -> Attribute(msg) {
  case kind {
    Chevron -> class("ui-breadcrumb-chevron")
    Slash -> class("ui-breadcrumb-slash")
    Dot -> class("ui-breadcrumb-dot")
  }
}
