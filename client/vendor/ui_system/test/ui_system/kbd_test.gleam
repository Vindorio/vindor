import birdie
import lustre/element
import lustre/element/html
import ui_system/kbd

pub fn kbd_test() {
  html.div([], [
    kbd.kbd([], [html.text("Esc")]),
    kbd.shortcut([kbd.small()], ["⌘", "K"]),
    kbd.shortcut_with_plus([kbd.large()], ["Ctrl", "Shift", "P"]),
  ])
  |> element.to_string
  |> birdie.snap(title: "kbd variants")
}
