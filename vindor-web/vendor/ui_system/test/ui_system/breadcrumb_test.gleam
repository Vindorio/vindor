import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/breadcrumb

pub fn breadcrumb_default_test() {
  breadcrumb.breadcrumb([], [
    breadcrumb.link([attribute.href("/")], [html.text("Home")]),
    breadcrumb.link([attribute.href("/docs")], [html.text("Docs")]),
    breadcrumb.current([], [html.text("Breadcrumb")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "breadcrumb default")
}

pub fn breadcrumb_ellipsis_test() {
  breadcrumb.labelled(
    "Fil d'Ariane",
    [breadcrumb.separators(breadcrumb.Slash)],
    [
      breadcrumb.link([attribute.href("/")], [html.text("Accueil")]),
      breadcrumb.ellipsis([], "Show 2 more"),
      breadcrumb.current([], [html.text("Page")]),
    ],
  )
  |> element.to_string
  |> birdie.snap(title: "breadcrumb labelled with ellipsis")
}

pub fn breadcrumb_single_item_test() {
  // One item gets no separator.
  breadcrumb.breadcrumb([breadcrumb.separators(breadcrumb.Dot)], [
    breadcrumb.current([], [html.text("Home")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "breadcrumb single item")
}

pub fn breadcrumb_lustre_ui_test() {
  // lustre_ui's shape: items hold their own links, separators are explicit.
  breadcrumb.breadcrumb([], [
    breadcrumb.item([], [html.a([attribute.href("/")], [html.text("Home")])]),
    breadcrumb.chevron([]),
    breadcrumb.item([], [html.a([attribute.href("/a")], [html.text("A")])]),
    breadcrumb.slash([]),
    breadcrumb.item([], [html.a([attribute.href("/b")], [html.text("B")])]),
    breadcrumb.dot([]),
    breadcrumb.separator([], html.text("|")),
    breadcrumb.current([], [html.text("Page")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "breadcrumb lustre_ui shape")
}
