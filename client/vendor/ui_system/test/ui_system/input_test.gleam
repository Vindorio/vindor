import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/input
import ui_system/textarea

pub fn input_default_test() {
  input.input([attribute.placeholder("Search")])
  |> element.to_string
  |> birdie.snap(title: "input default")
}

pub fn input_variants_test() {
  html.div([], [
    input.input([input.small(), attribute.type_("email")]),
    input.input([input.large(), input.invalid(True)]),
    input.input([input.invalid(False), attribute.disabled(True)]),
  ])
  |> element.to_string
  |> birdie.snap(title: "input variants")
}

pub fn input_container_test() {
  input.container([input.large()], [
    input.leading([], [html.text("https://")]),
    input.input([attribute.aria_label("Website")]),
    input.trailing([], [html.button([], [html.text("Go")])]),
  ])
  |> element.to_string
  |> birdie.snap(title: "input container")
}

pub fn textarea_test() {
  html.div([], [
    textarea.textarea([textarea.rows(4)], "Hello"),
    textarea.textarea(
      [
        textarea.auto_grow(),
        textarea.min_rows(2),
        textarea.max_rows(8),
        textarea.small(),
        textarea.invalid(True),
      ],
      "",
    ),
  ])
  |> element.to_string
  |> birdie.snap(title: "textarea variants")
}
