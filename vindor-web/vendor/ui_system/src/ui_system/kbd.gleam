//// Keyboard keys: monospace keycaps with a 1px border and a 1px line under
//// them.
////
//// ```gleam
//// html.p([], [html.text("Press "), kbd.kbd([], [html.text("Esc")])])
//// kbd.shortcut([], ["⌘", "K"])
//// ```

import gleam/list
import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// One key: a `<kbd>`.
pub fn kbd(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  html.kbd([class("ui-kbd"), ..attributes], children)
}

/// A key combination, pressed together: one `<kbd>` per key inside an outer
/// `<kbd>`, as the HTML spec suggests.
pub fn shortcut(
  attributes: List(Attribute(msg)),
  keys: List(String),
) -> Element(msg) {
  html.kbd(
    [class("ui-kbd-shortcut"), ..attributes],
    list.map(keys, fn(key) { kbd([], [html.text(key)]) }),
  )
}

/// Like `shortcut`, with a faint "+" between the keys: Ctrl + Shift + P.
pub fn shortcut_with_plus(
  attributes: List(Attribute(msg)),
  keys: List(String),
) -> Element(msg) {
  html.kbd(
    [class("ui-kbd-shortcut"), ..attributes],
    list.map(keys, fn(key) { kbd([], [html.text(key)]) })
      |> list.intersperse(
        html.span([class("ui-kbd-plus"), attribute.aria_hidden(True)], [
          html.text("+"),
        ]),
      ),
  )
}

/// Smaller keys, for dense UI such as menu items.
pub fn small() -> Attribute(msg) {
  class("ui-kbd-small")
}

pub fn large() -> Attribute(msg) {
  class("ui-kbd-large")
}
