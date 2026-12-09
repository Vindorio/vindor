//// App bars: the strip across the top of an app. A sticky `<header>` with
//// the brand at the left, the main navigation (`<nav aria-label="Main">`)
//// next to it, and trailing items such as status chips or counts at the
//// right. The current link has `aria-current="page"` and a 2px underline in
//// the role's colour (primary unless you set one).
////
//// ```gleam
//// app_bar.app_bar(
////   [],
////   brand: html.a([attribute.href("/")], [html.text("Vindor")]),
////   links: [
////     app_bar.link("/", "Pursuits", current: True),
////     app_bar.link("/search", "Search", current: False),
////     app_bar.link("/settings", "Settings", current: False),
////   ],
////   trailing: [badge.count([role.danger()], 3)],
//// )
//// ```
////
//// Links are plain `<a href>`, so a Lustre app's modem router handles them.
//// When the bar is narrower than about 640px, the links move to a second
//// row under the brand and scroll sideways; there is no menu button and no
//// JavaScript.

import gleam/list
import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A link in the bar's main navigation. Make one with `link`.
pub opaque type Link(msg) {
  Link(href: String, label: String, current: Bool)
}

/// A navigation link. Mark the page you are on with `current: True`.
pub fn link(href: String, label: String, current current: Bool) -> Link(msg) {
  Link(href:, label:, current:)
}

/// The bar: a `<header>`. The attributes go on the `<header>`. An empty
/// `links` list leaves out the `<nav>`; an empty `trailing` list leaves out
/// the trailing group.
pub fn app_bar(
  attributes: List(Attribute(msg)),
  brand brand: Element(msg),
  links links: List(Link(msg)),
  trailing trailing: List(Element(msg)),
) -> Element(msg) {
  html.header([class("ui-app-bar"), ..attributes], [
    html.div([class("ui-app-bar-inner")], [
      html.div([class("ui-app-bar-brand")], [brand]),
      case links {
        [] -> element.none()
        _ ->
          html.nav([class("ui-app-bar-nav"), attribute.aria_label("Main")], [
            html.ul([class("ui-app-bar-links")], list.map(links, link_view)),
          ])
      },
      case trailing {
        [] -> element.none()
        _ -> html.div([class("ui-app-bar-trailing")], trailing)
      },
    ]),
  ])
}

fn link_view(link: Link(msg)) -> Element(msg) {
  html.li([class("ui-app-bar-item")], [
    html.a(
      case link.current {
        True -> [
          class("ui-app-bar-link"),
          attribute.href(link.href),
          attribute.aria_current("page"),
        ]
        False -> [class("ui-app-bar-link"), attribute.href(link.href)]
      },
      [html.text(link.label)],
    ),
  ])
}
