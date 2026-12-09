import birdie
import lustre/element
import lustre/element/html
import ui_system/eyebrow
import ui_system/role

pub fn eyebrow_test() {
  html.div([], [
    eyebrow.eyebrow([], [html.text("Decision model")]),
    eyebrow.of(html.h3, [eyebrow.accent()], [html.text("Winner")]),
    eyebrow.eyebrow([eyebrow.role_colour(), role.danger()], [
      html.text("Errors"),
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "eyebrow variants")
}
