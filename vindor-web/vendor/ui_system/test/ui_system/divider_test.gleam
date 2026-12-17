import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/divider

pub fn divider_plain_test() {
  divider.divider([], [])
  |> element.to_string
  |> birdie.snap(title: "divider plain")
}

pub fn divider_labelled_test() {
  divider.divider([divider.dashed()], [html.text("or")])
  |> element.to_string
  |> birdie.snap(title: "divider labelled")
}

pub fn divider_variants_test() {
  html.div([], [
    divider.divider([divider.vertical()], []),
    divider.divider([divider.strong()], []),
    divider.divider([divider.vertical(), divider.strong()], [
      html.text("and"),
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "divider variants")
}

pub fn divider_lustre_ui_test() {
  html.ul([], [
    divider.of(html.li, [attribute.role("separator")], []),
    divider.of(html.div, [], [html.text("or")]),
    divider.divider(
      [
        divider.colour("red"),
        divider.gap("1rem"),
        divider.margin("1rem"),
        divider.size_x("2px"),
        divider.size_y("2px"),
      ],
      [],
    ),
  ])
  |> element.to_string
  |> birdie.snap(title: "divider of and css variables")
}
