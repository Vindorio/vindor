import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/role
import ui_system/tag

pub fn tag_default_test() {
  tag.tag([], [html.text("bool")])
  |> element.to_string
  |> birdie.snap(title: "tag default")
}

pub fn tag_variants_test() {
  html.div([], [
    tag.tag([role.base(), tag.large()], [html.text("String")]),
    tag.of(html.button, [tag.selected(True), attribute.aria_pressed("true")], [
      html.text("lustre"),
    ]),
    tag.tag([tag.selected(False)], [html.text("plain")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "tag variants")
}

pub fn tag_removable_test() {
  tag.removable(
    [role.success()],
    [html.text("gleam")],
    on_remove: Nil,
    label: "gleam",
  )
  |> element.to_string
  |> birdie.snap(title: "tag removable")
}

pub fn tag_lustre_ui_test() {
  html.div([], [
    tag.tag([tag.solid(), tag.primary()], [html.text("solid")]),
    tag.tag([tag.soft(), tag.greyscale()], [html.text("soft")]),
    tag.tag([tag.outline(), tag.error()], [html.text("outline")]),
    tag.tag([tag.warning()], [html.text("warning")]),
    tag.tag([tag.success()], [html.text("success")]),
    tag.tag([tag.info()], [html.text("info")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "tag lustre_ui variants and colours")
}
