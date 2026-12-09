import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/field
import ui_system/fieldset
import ui_system/input

pub fn field_default_test() {
  field.wired(
    [],
    id: "name",
    label: [html.text("Name")],
    help: [],
    error: [],
    control: fn(wiring) { input.input(wiring) },
  )
  |> element.to_string
  |> birdie.snap(title: "field default")
}

pub fn field_help_and_error_test() {
  field.wired(
    [field.required(), field.horizontal(), field.eyebrow()],
    id: "email",
    label: [html.text("Email")],
    help: [html.text("We'll send a link.")],
    error: [html.text("Needs an @.")],
    control: fn(wiring) {
      input.input([attribute.type_("email"), attribute.required(True), ..wiring])
    },
  )
  |> element.to_string
  |> birdie.snap(title: "field help and error")
}

pub fn wiring_none_test() {
  assert field.wiring("a", has_help: False, has_error: False)
    == [attribute.id("a")]
}

pub fn wiring_help_test() {
  assert field.wiring("a", has_help: True, has_error: False)
    == [attribute.id("a"), attribute.aria_describedby("a-help")]
}

pub fn wiring_error_test() {
  assert field.wiring("a", has_help: True, has_error: True)
    == [
      attribute.id("a"),
      attribute.aria_describedby("a-help a-error"),
      attribute.attribute("aria-invalid", "true"),
      attribute.aria_errormessage("a-error"),
    ]
}

pub fn fieldset_test() {
  fieldset.fieldset(
    [fieldset.bordered(), fieldset.horizontal()],
    [html.text("Notify me about")],
    [html.text("children")],
  )
  |> element.to_string
  |> birdie.snap(title: "fieldset")
}

pub fn field_lustre_ui_test() {
  html.div([], [
    field.field(
      [field.error(), field.label_end(), field.message_centre()],
      [html.text("Email")],
      input.input([attribute.type_("email")]),
      [html.text("Needs an @.")],
    ),
    field.with_label(
      [field.label_centre(), field.primary()],
      [html.text("Name")],
      input.input([]),
    ),
    field.with_message(
      [field.message_start(), field.message_end(), field.greyscale()],
      input.input([attribute.aria_label("Search")]),
      [html.text("Press enter")],
    ),
    field.of(
      html.div,
      [field.label_start(), field.warning(), field.success(), field.info()],
      [],
      input.input([]),
      [],
    ),
  ])
  |> element.to_string
  |> birdie.snap(title: "field lustre_ui shape")
}

pub fn field_error_message_test() {
  field.error_message([], "email", [html.text("Needs an @.")])
  |> element.to_string
  |> birdie.snap(title: "field error message part")
}
