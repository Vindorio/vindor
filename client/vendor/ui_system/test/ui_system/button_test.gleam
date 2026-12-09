import birdie
import lustre/element
import lustre/element/html
import ui_system/button
import ui_system/role

pub fn button_default_test() {
  button.button([], [html.text("Follow")])
  |> element.to_string
  |> birdie.snap(title: "button default")
}

pub fn button_variants_test() {
  html.div([], [
    button.button([button.soft(), button.small()], [html.text("Soft")]),
    button.button([button.outline(), role.danger()], [html.text("Delete")]),
    button.link([button.ghost(), button.round()], [html.text("Link")]),
    button.button([button.icon(), button.disabled(True)], [html.text("×")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "button variants")
}

pub fn button_badges_test() {
  button.button([], [
    html.text("Search"),
    button.shortcut_badge([], ["⌘", "K"]),
    button.count_badge([], 3),
    button.count_badge([], 100),
  ])
  |> element.to_string
  |> birdie.snap(title: "button badges")
}

pub fn button_css_variables_test() {
  button.button(
    [
      button.clear(),
      button.background("red"),
      button.background_hover("blue"),
      button.border("green"),
      button.border_hover("lime"),
      button.border_width("2px"),
      button.height("3rem"),
      button.min_height("2rem"),
      button.padding_x("1rem"),
      button.radius("0"),
      button.text("white"),
    ],
    [html.text("Custom")],
  )
  |> element.to_string
  |> birdie.snap(title: "button css variables")
}

pub fn button_submit_test() {
  html.div([], [
    button.submit([], [html.text("Send")]),
    button.of(html.div, [], [html.text("Div")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "button submit and of")
}
