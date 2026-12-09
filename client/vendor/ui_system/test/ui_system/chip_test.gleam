import birdie
import lustre/element
import lustre/element/html
import ui_system/chip

pub fn chip_test() {
  html.div([], [
    chip.chip([], [html.text("Required")]),
    chip.chip([chip.mono()], [html.text("Jev.Confidence")]),
    chip.of(html.strong, [chip.accent()], [html.text("Winner")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "chip variants")
}
