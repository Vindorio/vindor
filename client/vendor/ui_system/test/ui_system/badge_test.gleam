import birdie
import lustre/element
import lustre/element/html
import ui_system/badge
import ui_system/role

pub fn badge_default_test() {
  badge.badge([], [html.text("New")])
  |> element.to_string
  |> birdie.snap(title: "badge default")
}

pub fn badge_variants_test() {
  html.div([], [
    badge.badge([badge.soft(), role.success()], [html.text("Published")]),
    badge.badge([badge.outline(), badge.square()], [
      badge.indicator([badge.live()]),
      html.text("Live"),
    ]),
    badge.badge([badge.round(), role.danger()], [badge.indicator([])]),
    badge.of(html.a, [badge.soft()], [html.text("Link")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "badge variants")
}

pub fn badge_count_test() {
  html.div([], [
    badge.count([], 7),
    badge.count([role.danger()], 99),
    badge.count([role.danger()], 100),
  ])
  |> element.to_string
  |> birdie.snap(title: "badge counts")
}

pub fn count_label_test() {
  assert badge.count_label(0, 99) == "0"
  assert badge.count_label(-3, 99) == "0"
  assert badge.count_label(99, 99) == "99"
  assert badge.count_label(100, 99) == "99+"
  assert badge.count_label(12, 9) == "9+"
}

pub fn badge_lustre_ui_test() {
  html.div([], [
    badge.badge([badge.primary()], [html.text("Primary")]),
    badge.badge([badge.secondary()], [html.text("Secondary")]),
    badge.badge([badge.success()], [html.text("Success")]),
    badge.badge([badge.warning()], [html.text("Warning")]),
    badge.badge(
      [
        badge.danger(),
        badge.pill(),
        badge.background("red"),
        badge.background_hover("darkred"),
        badge.border("black"),
        badge.border_hover("gray"),
        badge.border_width("2px"),
        badge.padding("4px", "2px"),
        badge.padding_x("4px"),
        badge.padding_y("2px"),
        badge.radius("0"),
        badge.text("white"),
      ],
      [html.text("Danger")],
    ),
  ])
  |> element.to_string
  |> birdie.snap(title: "badge lustre_ui colours and variables")
}
