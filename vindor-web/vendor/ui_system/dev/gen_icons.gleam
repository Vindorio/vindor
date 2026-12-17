//// Generates `src/ui_system/icon.gleam` from the Radix Icons SVGs
//// (github.com/radix-ui/icons, `packages/radix-icons/icons`, MIT). The
//// generated module is committed; this only runs when the icon set changes.
////
//// 1. Download the SVGs into a scratch folder (read-only, nothing is pushed):
////
////    ```sh
////    mkdir -p build/radix-icons/svg
////    sha=$(gh api repos/radix-ui/icons/commits/main --jq .sha)
////    gh api repos/radix-ui/icons/contents/packages/radix-icons/icons \
////      --jq '.[].name' |
////      xargs -P 16 -I{} curl -sfL -o build/radix-icons/svg/{} \
////        "https://raw.githubusercontent.com/radix-ui/icons/$sha/packages/radix-icons/icons/{}"
////    ```
////
//// 2. Generate and format the module:
////
////    ```sh
////    gleam run -m gen_icons -- build/radix-icons/svg
////    gleam format src/ui_system/icon.gleam
////    ```
////
//// Every icon becomes `pub fn <snake_name>(attributes)`, and every name
//// lustre_ui v0.6 gave an icon differently (`close`, `cross`, `pencil_alt`,
//// `alignment_*`, …) becomes an alias for it, so code written against
//// `lustre/ui/icon` compiles unchanged. The SVG's own
//// width, height and `fill="currentColor"` on shapes are dropped: the root
//// gets `fill="currentColor"` and the `ui-icon` class sizes it. Mask ids are
//// prefixed with the icon name so several icons can share a page.

import argv
import gleam/io
import gleam/list
import gleam/string
import simplifile

const default_input = "build/radix-icons/svg"

const output = "src/ui_system/icon.gleam"

/// Icon names that would clash with the module's own functions get `_icon`.
const reserved = [
  "sized", "labelled", "all", "names", "icon", "xs", "sm", "md", "lg", "xl",
]

/// lustre_ui v0.6's icon names that differ from the Radix file names, as
/// `#(lustre_ui name, our function)`. lustre_ui named the first of a numbered
/// pair after the icon and the second `_alt`, spelt centre and colour the
/// British way, and took a few names from older Radix releases.
const aliases = [
  #("alignment_bottom", "align_bottom"),
  #("alignment_centre_horizontally", "align_center_horizontally"),
  #("alignment_centre_vertically", "align_center_vertically"),
  #("alignment_left", "align_left"),
  #("alignment_right", "align_right"),
  #("alignment_top", "align_top"),
  #("close", "cross_1"),
  #("colour_wheel", "color_wheel"),
  #("component", "component_1"),
  #("component_alt", "component_2"),
  #("cross", "cross_2"),
  #("crosshair", "crosshair_1"),
  #("crosshair_alt", "crosshair_2"),
  #("drag_handle_dots_alt", "drag_handle_dots_2"),
  #("font_letter_capitalcase", "letter_case_capitalize"),
  #("font_letter_case_toggle", "letter_case_toggle"),
  #("font_letter_lowercase", "letter_case_lowercase"),
  #("font_letter_uppercase", "letter_case_uppercase"),
  #("half", "half_1"),
  #("half_alt", "half_2"),
  #("link", "link_1"),
  #("link_alt", "link_2"),
  #("link_break", "link_break_1"),
  #("link_break_alt", "link_break_2"),
  #("link_none", "link_none_1"),
  #("link_none_alt", "link_none_2"),
  #("lock_open", "lock_open_1"),
  #("lock_open_alt", "lock_open_2"),
  #("pencil", "pencil_1"),
  #("pencil_alt", "pencil_2"),
  #("share", "share_1"),
  #("share_alt", "share_2"),
  #("space_even_horizontally", "space_evenly_horizontally"),
  #("space_even_vertically", "space_evenly_vertically"),
  #("switches_logo", "stitches_logo"),
  #("text_align_centre", "text_align_center"),
]

/// This module's own earlier names, kept so code using them still compiles.
const old_names = [#("size_icon", "size")]

type Node {
  Node(name: String, attributes: List(#(String, String)), children: List(Node))
}

pub fn main() -> Nil {
  let input = case argv.load().arguments {
    [dir, ..] -> dir
    [] -> default_input
  }
  let assert Ok(files) = simplifile.read_directory(input)
  let icons =
    files
    |> list.filter(string.ends_with(_, ".svg"))
    |> list.sort(string.compare)
    |> list.map(fn(file) {
      let assert Ok(source) = simplifile.read(input <> "/" <> file)
      let stem = string.drop_end(file, 4)
      #(stem, function_name(stem), parse_svg(stem, source))
    })

  let module =
    string.join(
      [
        header(),
        ..list.map(icons, fn(icon) {
          let #(stem, name, nodes) = icon
          render_icon(stem, name, nodes)
        })
      ],
      "\n",
    )
    <> "\n"
    <> render_aliases(icons)
    <> "\n"
    <> render_all(icons)

  let assert Ok(_) = simplifile.write(output, module)
  io.println(
    "wrote "
    <> output
    <> " ("
    <> string.inspect(list.length(icons))
    <> " icons); now run `gleam format "
    <> output
    <> "`",
  )
}

fn function_name(stem: String) -> String {
  let name = string.replace(stem, "-", "_")
  case list.contains(reserved, name) {
    True -> name <> "_icon"
    False -> name
  }
}

// PARSING ---------------------------------------------------------------------
// Radix SVGs are machine-written and regular: one <svg> root, self-closing
// shapes, and the odd <mask> with children. Attribute values never contain
// quotes or angle brackets, so a small hand parser is enough.

fn parse_svg(stem: String, source: String) -> List(Node) {
  let assert Ok(#(_, after_open)) = string.split_once(source, "<svg")
  let assert Ok(#(_, body)) = string.split_once(after_open, ">")
  let assert Ok(#(body, _)) = string.split_once(body, "</svg>")
  let #(nodes, _) = parse_nodes(body, [])
  list.map(nodes, rename_ids(_, stem))
}

fn parse_nodes(source: String, acc: List(Node)) -> #(List(Node), String) {
  let source = string.trim_start(source)
  case source {
    "" -> #(list.reverse(acc), "")
    "</" <> rest -> {
      let assert Ok(#(_, rest)) = string.split_once(rest, ">")
      #(list.reverse(acc), rest)
    }
    "<" <> rest -> {
      let assert Ok(#(tag, rest)) = string.split_once(rest, ">")
      let self_closing = string.ends_with(tag, "/")
      let tag = case self_closing {
        True -> string.drop_end(tag, 1)
        False -> tag
      }
      let #(name, attribute_source) = case string.split_once(tag, " ") {
        Ok(pair) -> pair
        Error(_) -> #(tag, "")
      }
      let attributes = parse_attributes(attribute_source, [])
      case self_closing {
        True -> parse_nodes(rest, [Node(name, attributes, []), ..acc])
        False -> {
          let #(children, rest) = parse_nodes(rest, [])
          parse_nodes(rest, [Node(name, attributes, children), ..acc])
        }
      }
    }
    _ -> panic as { "unexpected text in SVG: " <> source }
  }
}

fn parse_attributes(
  source: String,
  acc: List(#(String, String)),
) -> List(#(String, String)) {
  case string.split_once(source, "=\"") {
    Error(_) -> list.reverse(acc)
    Ok(#(name, rest)) -> {
      let assert Ok(#(value, rest)) = string.split_once(rest, "\"")
      parse_attributes(rest, [#(string.trim(name), value), ..acc])
    }
  }
}

/// `id="a"` → `id="ui-icon-panel-left-a"`, and `url(#a)` to match.
fn rename_ids(node: Node, stem: String) -> Node {
  let prefix = "ui-icon-" <> stem <> "-"
  let attributes =
    list.map(node.attributes, fn(pair) {
      case pair {
        #("id", id) -> #("id", prefix <> id)
        #(name, value) -> #(
          name,
          string.replace(value, "url(#", "url(#" <> prefix),
        )
      }
    })
  Node(
    ..node,
    attributes: attributes,
    children: list.map(node.children, rename_ids(_, stem)),
  )
}

// RENDERING -------------------------------------------------------------------

fn render_icon(stem: String, name: String, nodes: List(Node)) -> String {
  "/// The Radix `"
  <> stem
  <> "` icon.\npub fn "
  <> name
  <> "(attributes: List(Attribute(msg))) -> Element(msg) {\n  icon(attributes, ["
  <> string.join(list.map(nodes, render_node), ", ")
  <> "])\n}\n"
}

fn render_node(node: Node) -> String {
  let attributes =
    node.attributes
    // The root sets fill="currentColor"; shapes inherit it. A mask keeps its
    // own fill because mask contents don't inherit from the root.
    |> list.filter(fn(pair) {
      node.name == "mask" || pair != #("fill", "currentColor")
    })
    |> list.map(fn(pair) {
      "attribute(" <> quote(pair.0) <> ", " <> quote(pair.1) <> ")"
    })
    |> string.join(", ")
  case node.name {
    "path" | "rect" | "circle" ->
      "svg." <> node.name <> "([" <> attributes <> "])"
    "mask" ->
      "svg.mask(["
      <> attributes
      <> "], ["
      <> string.join(list.map(node.children, render_node), ", ")
      <> "])"
    other -> panic as { "no svg function for <" <> other <> ">" }
  }
}

fn render_aliases(icons: List(#(String, String, List(Node)))) -> String {
  let names = list.map(icons, fn(icon) { icon.1 })
  "// LUSTRE_UI NAMES -------------------------------------------------------------\n\n"
  <> string.join(
    list.map(list.append(aliases, old_names), fn(alias) {
      let #(alias, target) = alias
      let doc = case list.contains(old_names, #(alias, target)) {
        True -> "/// The earlier name of `"
        False -> "/// lustre_ui's name for `"
      }
      // A missing target means the icon set changed: fix the table above.
      let assert True = list.contains(names, target)
      let assert False = list.contains(names, alias)
      doc
      <> target
      <> "`.\npub fn "
      <> alias
      <> "(attributes: List(Attribute(msg))) -> Element(msg) {\n  "
      <> target
      <> "(attributes)\n}\n"
    }),
    "\n",
  )
}

fn render_all(icons: List(#(String, String, List(Node)))) -> String {
  "/// Every icon with its function name, for pickers and galleries.\n"
  <> "pub fn all() -> List(#(String, fn(List(Attribute(msg))) -> Element(msg))) {\n  ["
  <> string.join(
    list.map(icons, fn(icon) { "#(" <> quote(icon.1) <> ", " <> icon.1 <> ")" }),
    ", ",
  )
  <> "]\n}\n"
}

fn quote(text: String) -> String {
  "\"" <> text <> "\""
}

fn header() -> String {
  "//// Icons: the full [Radix Icons](https://github.com/radix-ui/icons) set
//// (MIT, © 2022 WorkOS). Each is a 15×15 glyph drawn in `currentColor` and
//// sized 1em, so it takes the colour and size of the text around it.
////
//// ```gleam
//// html.span([], [icon.check([]), html.text(\"Saved\")])
//// icon.gear([icon.sized(\"20px\")])
//// icon.labelled(icon.trash, \"Delete\", [])
//// ```
////
//// Icons are decorative by default (`aria-hidden=\"true\"`): put the meaning
//// in nearby text, an `aria-label` on the button around it, or use
//// `labelled`.
////
//// Names follow lustre_ui's `lustre/ui/icon` too: its spellings (`close`,
//// `cross`, `pencil_alt`, `alignment_left`, …) are aliases of the Radix
//// names, and `xs` to `xl` size an icon to the text scale.
////
//// Generated by `dev/gen_icons.gleam`; do not edit by hand.

import lustre/attribute.{type Attribute, attribute}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg

/// Set an icon's width and height to any CSS length, e.g. `icon.sized(\"24px\")`
/// or `icon.sized(\"var(--ui-text-xl)\")`. Without it an icon is 1em square.
/// (`icon.size` is the Radix `size` icon, as in lustre_ui.)
pub fn sized(css: String) -> Attribute(msg) {
  attribute.styles([#(\"width\", css), #(\"height\", css)])
}

/// Size the icon to the extra-small text size, `--ui-text-xs`.
pub fn xs() -> Attribute(msg) {
  attribute.class(\"ui-icon-xs\")
}

/// Size the icon to the small text size, `--ui-text-sm`.
pub fn sm() -> Attribute(msg) {
  attribute.class(\"ui-icon-sm\")
}

/// Size the icon to the body text size, `--ui-text-md`.
pub fn md() -> Attribute(msg) {
  attribute.class(\"ui-icon-md\")
}

/// Size the icon to the large text size, `--ui-text-lg`.
pub fn lg() -> Attribute(msg) {
  attribute.class(\"ui-icon-lg\")
}

/// Size the icon to the extra-large text size, `--ui-text-xl`.
pub fn xl() -> Attribute(msg) {
  attribute.class(\"ui-icon-xl\")
}

/// An icon that carries meaning on its own: wraps it in a
/// `<span role=\"img\" aria-label=…>`, so screen readers announce the label.
pub fn labelled(
  icon: fn(List(Attribute(msg))) -> Element(msg),
  label: String,
  attributes: List(Attribute(msg)),
) -> Element(msg) {
  html.span(
    [
      attribute.class(\"ui-icon-labelled\"),
      attribute.role(\"img\"),
      attribute.aria_label(label),
    ],
    [icon(attributes)],
  )
}

fn icon(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Element(msg) {
  svg.svg(
    [
      attribute.class(\"ui-icon\"),
      attribute(\"viewBox\", \"0 0 15 15\"),
      attribute(\"fill\", \"currentColor\"),
      attribute(\"aria-hidden\", \"true\"),
      attribute(\"focusable\", \"false\"),
      ..attributes
    ],
    children,
  )
}

// ICONS -----------------------------------------------------------------------
"
}
