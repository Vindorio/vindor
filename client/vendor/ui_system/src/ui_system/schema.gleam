//// Type signatures and schema fields, TypeSafe style: the type comes first
//// as a square mono pill, then the field name in mono semibold, an inverted
//// "Required" chip, a description, and nested fields indented behind a 1px
//// left rule.
////
//// ```gleam
//// schema.schema([], [
////   schema.field(
////     name: "author",
////     type_: "Author",
////     required: True,
////     description: "Who wrote the post.",
////     children: [
////       schema.field(name: "handle", type_: "String", required: True,
////         description: "", children: []),
////     ],
////   ),
//// ])
//// ```
////
//// `signature` is the pill on its own, for use inline in prose.

import gleam/string
import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A list of fields.
pub fn schema(
  attributes: List(Attribute(msg)),
  fields: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-schema"), ..attributes], fields)
}

/// One field. An empty `description` is left out; `children` are nested
/// fields, shown indented.
pub fn field(
  name name: String,
  type_ type_: String,
  required required: Bool,
  description description: String,
  children children: List(Element(msg)),
) -> Element(msg) {
  html.div([class("ui-schema-field")], [
    html.div([class("ui-schema-head")], [
      signature(type_),
      html.code([class("ui-schema-name")], [html.text(name)]),
      case required {
        True ->
          html.span([class("ui-schema-required")], [html.text("Required")])
        False -> element.none()
      },
    ]),
    case string.trim(description) {
      "" -> element.none()
      _ -> html.p([class("ui-schema-description")], [html.text(description)])
    },
    case children {
      [] -> element.none()
      _ -> html.div([class("ui-schema-children")], children)
    },
  ])
}

/// A type signature as a mono pill: `List(String)`, `fn(a) -> b`.
pub fn signature(text: String) -> Element(msg) {
  html.code([class("ui-schema-type")], [html.text(text)])
}
