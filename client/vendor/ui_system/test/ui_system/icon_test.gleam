import birdie
import gleam/list
import gleam/set
import lustre/element
import lustre/element/html
import ui_system/icon

pub fn icon_default_test() {
  icon.check([])
  |> element.to_string
  |> birdie.snap(title: "icon check")
}

pub fn icon_size_and_label_test() {
  html.div([], [
    icon.gear([icon.sized("24px")]),
    icon.check([icon.lg()]),
    icon.labelled(icon.trash, "Delete", []),
  ])
  |> element.to_string
  |> birdie.snap(title: "icon size and label")
}

pub fn icon_mask_ids_are_unique_test() {
  // Masked icons get ids prefixed with their name so they can share a page.
  icon.panel_left([])
  |> element.to_string
  |> birdie.snap(title: "icon panel_left with mask")
}

pub fn all_icons_test() {
  let names = list.map(icon.all(), fn(pair) { pair.0 })
  assert list.length(names) == 332
  assert set.size(set.from_list(names)) == 332
  assert list.contains(names, "size")
  assert list.contains(names, "magnifying_glass")
}

pub fn lustre_ui_names_test() {
  // lustre_ui's names are aliases that render the same glyph.
  assert element.to_string(icon.close([]))
    == element.to_string(icon.cross_1([]))
  assert element.to_string(icon.cross([]))
    == element.to_string(icon.cross_2([]))
  assert element.to_string(icon.pencil_alt([]))
    == element.to_string(icon.pencil_2([]))
  assert element.to_string(icon.alignment_centre_vertically([]))
    == element.to_string(icon.align_center_vertically([]))
  assert element.to_string(icon.size_icon([]))
    == element.to_string(icon.size([]))
}
