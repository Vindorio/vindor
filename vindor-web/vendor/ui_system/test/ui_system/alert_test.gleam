import birdie
import lustre/element
import lustre/element/html
import ui_system/alert
import ui_system/icon
import ui_system/role

pub fn alert_default_test() {
  alert.alert([], [
    alert.indicator(icon.info_circled([])),
    alert.title([], [html.text("Heads up")]),
    alert.content([], [html.text("Something changed.")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "alert default")
}

pub fn alert_variants_test() {
  html.div([], [
    alert.alert([alert.soft(), role.warning()], [
      alert.title([], [html.text("Soft")]),
    ]),
    alert.polite([alert.solid(), role.danger()], [
      alert.content([], [html.text("Solid, polite")]),
    ]),
    alert.of(html.section, [alert.outline()], [
      alert.content([], [html.text("A section")]),
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "alert variants")
}

pub fn alert_lustre_ui_test() {
  html.div([], [
    alert.alert([alert.primary(), alert.square()], [html.text("Primary")]),
    alert.alert([alert.secondary(), alert.round()], [html.text("Secondary")]),
    alert.alert([alert.success(), alert.pill()], [html.text("Success")]),
    alert.alert([alert.warning()], [html.text("Warning")]),
    alert.alert(
      [
        alert.danger(),
        alert.background("pink"),
        alert.border("red"),
        alert.indicator_size("20px"),
        alert.padding(x: "1rem", y: "0.5rem"),
        alert.padding_x("1rem"),
        alert.padding_y("0.5rem"),
        alert.radius("4px"),
        alert.text("black"),
        alert.title_margin("2px"),
        alert.title_weight("700"),
      ],
      [html.text("Danger")],
    ),
  ])
  |> element.to_string
  |> birdie.snap(title: "alert lustre_ui colours and variables")
}
