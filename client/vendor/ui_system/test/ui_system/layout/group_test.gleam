import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/button
import ui_system/layout/group

fn buttons() {
  [
    button.button([button.outline()], [html.text("Left")]),
    button.button([button.outline()], [html.text("Right")]),
  ]
}

pub fn group_default_test() {
  group.group([attribute.aria_label("Alignment")], buttons())
  |> element.to_string
  |> birdie.snap(title: "group default")
}

pub fn group_variants_test() {
  html.div([], [
    group.group([group.horizontal()], buttons()),
    group.group([group.vertical()], buttons()),
    group.of(html.span, [], buttons()),
  ])
  |> element.to_string
  |> birdie.snap(title: "group variants")
}
