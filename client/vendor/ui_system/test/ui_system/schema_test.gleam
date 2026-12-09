import birdie
import lustre/element
import ui_system/schema

pub fn schema_fields_test() {
  schema.schema([], [
    schema.field(
      name: "text",
      type_: "String",
      required: True,
      description: "The post's text.",
      children: [],
    ),
    schema.field(
      name: "reply",
      type_: "Option(ReplyRef)",
      required: False,
      description: "",
      children: [
        schema.field(
          name: "root",
          type_: "StrongRef",
          required: True,
          description: "Top of the thread.",
          children: [],
        ),
      ],
    ),
  ])
  |> element.to_string
  |> birdie.snap(title: "schema fields")
}

pub fn schema_signature_test() {
  schema.signature("fn(a) -> b")
  |> element.to_string
  |> birdie.snap(title: "schema signature")
}
