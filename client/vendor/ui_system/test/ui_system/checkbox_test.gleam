import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/checkbox
import ui_system/radio
import ui_system/switch

pub fn checkbox_test() {
  html.div([], [
    checkbox.checkbox([attribute.aria_label("Select row")]),
    checkbox.checkbox([
      checkbox.small(),
      checkbox.indeterminate(True),
      checkbox.invalid(True),
    ]),
    checkbox.with_label([checkbox.large(), attribute.checked(True)], [
      html.text("Remember me"),
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "checkbox variants")
}

pub fn radio_test() {
  radio.group("Who can reply", [radio.horizontal()], [
    radio.with_label([attribute.name("r"), attribute.value("a")], [
      html.text("Everyone"),
    ]),
    radio.row([attribute.name("r"), attribute.value("b"), radio.small()], [
      html.text("Following"),
    ]),
    radio.card(
      [attribute.name("r"), attribute.value("c"), radio.invalid(True)],
      [html.text("Nobody")],
      [html.text("Replies are off.")],
    ),
    radio.card([attribute.name("r")], [html.text("No description")], []),
  ])
  |> element.to_string
  |> birdie.snap(title: "radio group")
}

pub fn radio_group_unnamed_test() {
  radio.group("", [attribute.aria_labelledby("heading")], [])
  |> element.to_string
  |> birdie.snap(title: "radio group labelled by")
}

pub fn switch_test() {
  html.div([], [
    switch.switch([attribute.aria_label("Wi-Fi"), switch.small()]),
    switch.with_label([attribute.checked(True)], [html.text("Autoplay")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "switch variants")
}

pub fn checkbox_css_variables_test() {
  checkbox.checkbox([
    checkbox.background("white"),
    checkbox.background_hover("gray"),
    checkbox.border("black"),
    checkbox.border_hover("blue"),
    checkbox.border_width("2px"),
    checkbox.size("1rem"),
    checkbox.padding("2px"),
    checkbox.check_color("white"),
  ])
  |> element.to_string
  |> birdie.snap(title: "checkbox css variables")
}
