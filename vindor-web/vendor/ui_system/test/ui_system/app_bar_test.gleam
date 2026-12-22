import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/app_bar
import ui_system/badge
import ui_system/role

pub fn app_bar_default_test() {
  app_bar.app_bar(
    [],
    brand: html.a([attribute.href("/")], [html.text("Vindor")]),
    links: [
      app_bar.link("/", "Pursuits", current: True),
      app_bar.link("/search", "Search", current: False),
      app_bar.link("/settings", "Settings", current: False),
    ],
    trailing: [
      badge.badge([badge.soft(), role.success()], [html.text("Synced")]),
      badge.count([role.danger()], 3),
    ],
  )
  |> element.to_string
  |> birdie.snap(title: "app bar default")
}

pub fn app_bar_bare_test() {
  // No links and no trailing items: no <nav>, no trailing group.
  app_bar.app_bar(
    [role.base()],
    brand: html.text("Vindor"),
    links: [],
    trailing: [],
  )
  |> element.to_string
  |> birdie.snap(title: "app bar bare")
}
