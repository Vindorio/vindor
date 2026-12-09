import birdie
import lustre/element
import lustre/element/html
import ui_system/layout/centre

pub fn centre_default_test() {
  centre.centre([], html.p([], [html.text("Readable column")]))
  |> element.to_string
  |> birdie.snap(title: "centre default")
}

pub fn centre_variants_test() {
  html.div([], [
    centre.centre(
      [centre.inline(), centre.max_width("40rem"), centre.gutters("1rem")],
      html.p([], [html.text("Centred")]),
    ),
    centre.of(html.main, [], html.text("Page")),
  ])
  |> element.to_string
  |> birdie.snap(title: "centre variants")
}
