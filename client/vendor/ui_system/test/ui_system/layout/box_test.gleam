import birdie
import lustre/element
import lustre/element/html
import ui_system/layout/box

pub fn box_default_test() {
  box.box([], [html.text("Content")])
  |> element.to_string
  |> birdie.snap(title: "box default")
}

pub fn box_variants_test() {
  html.div([], [
    box.box([box.packed(), box.bordered()], [html.text("Packed")]),
    box.box([box.tight()], [html.text("Tight")]),
    box.box([box.relaxed()], [html.text("Relaxed")]),
    box.box([box.loose()], [html.text("Loose")]),
    box.box([box.space("3rem")], [html.text("Custom")]),
    box.of(html.section, [box.bordered()], [html.text("Section")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "box variants")
}
