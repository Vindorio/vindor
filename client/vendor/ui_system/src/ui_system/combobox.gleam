//// Combobox: a text input that filters a list of options as you type, for
//// picking one value from many. The list opens below the input, the matched
//// part of each label is highlighted, and the chosen option carries the
//// accent check.
////
//// ```gleam
//// combobox.combobox(
////   [
////     combobox.value(model.language),
////     combobox.placeholder("Pick a language"),
////     combobox.label("Language"),
////     combobox.on_change(UserPickedLanguage),
////   ],
////   [
////     combobox.option(value: "gleam", label: "Gleam"),
////     combobox.option(value: "elixir", label: "Elixir"),
////   ],
//// )
//// ```
////
//// Keyboard (WAI-ARIA combobox with list autocomplete): typing opens and
//// filters; ArrowDown/ArrowUp open and move; Home/End jump while open;
//// Enter picks; Escape closes the list, or clears the input when it is
//// already closed. The element is form-associated: give it a `name` and its
//// value is submitted with the form.
////
//// Call `register()` once in the browser before rendering it.

import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import lustre
import lustre/attribute.{type Attribute, attribute, class}
import lustre/component
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg
import lustre/event
import ui_system/internal/overlay_dom
import ui_system/internal/overlay_position
import ui_system/placement

/// The custom element's tag name: `"lustre-ui-combobox"`.
pub const name = "lustre-ui-combobox"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Register `<lustre-ui-combobox>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

/// One choice: the `value` reported by `on_change` and the `label` shown and
/// matched against. Build it with `option`.
pub type Item {
  Item(value: String, label: String)
}

/// One choice for `combobox`.
pub fn option(value value: String, label label: String) -> Item {
  Item(value:, label:)
}

/// A combobox over `options`. The options are rendered as `<option>`
/// children, which the element reads and re-reads when they change.
pub fn combobox(
  attributes: List(Attribute(msg)),
  options: List(Item),
) -> Element(msg) {
  element.element(
    name,
    [class("ui-combobox"), ..attributes],
    list.map(options, fn(option) {
      html.option([attribute.value(option.value)], option.label)
    }),
  )
}

// ATTRIBUTES ------------------------------------------------------------------

/// The selected value (controlled). The combobox then only changes when you
/// pass a new value: handle `on_change` and pass it back. `""` means none.
pub fn value(value: String) -> Attribute(msg) {
  attribute("value", value)
}

/// The value an uncontrolled combobox starts with.
pub fn default_value(value: String) -> Attribute(msg) {
  attribute("default-value", value)
}

/// Text shown in the empty input.
pub fn placeholder(text: String) -> Attribute(msg) {
  attribute("placeholder", text)
}

/// The accessible name of the input and its list. The input lives in the
/// element's shadow DOM, so a `<label for>` outside cannot reach it: use this.
pub fn label(text: String) -> Attribute(msg) {
  attribute("label", text)
}

/// What the open list says when nothing matches. Default "No matches".
pub fn empty_message(text: String) -> Attribute(msg) {
  attribute("empty-message", text)
}

/// The user picked an option (its value), or cleared the input (`""`).
/// The event's detail is `{ value: String }`.
pub fn on_change(handler: fn(String) -> msg) -> Attribute(msg) {
  event.on(
    "change",
    overlay_dom.own_detail(decode.at(["value"], decode.string))
      |> decode.map(handler),
  )
}

// COMPONENT -------------------------------------------------------------------

/// The empty-list text when `empty_message` is not set.
pub const default_empty_message = "No matches"

@internal
pub type Model {
  Model(
    options: List(Item),
    value: String,
    controlled: Bool,
    /// What the user has typed since they last picked something.
    query: String,
    /// True while the input shows `query` rather than the selected label.
    editing: Bool,
    open: Bool,
    /// Index into the filtered options, or -1.
    active: Int,
    placeholder: String,
    label: String,
    empty_message: String,
  )
}

@internal
pub type Msg {
  ParentSetValue(String)
  ParentSetDefaultValue(String)
  ParentSetPlaceholder(String)
  ParentSetLabel(String)
  ParentSetEmptyMessage(String)
  OptionsChanged(List(Item))
  UserTyped(String)
  UserPressedDown
  UserPressedUp
  UserPressedHome
  UserPressedEnd
  UserPressedEnter
  UserPressedEscape
  UserClickedInput
  UserClickedToggle
  UserHoveredOption(Int)
  UserClickedOption(Int)
  UserPressedPointer
  InputBlurred
  Connected
  Disconnected
}

/// The Lustre app behind `<lustre-ui-combobox>`, for tests.
@internal
pub fn app() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("value", fn(value) {
      Ok(ParentSetValue(value))
    }),
    component.on_attribute_change("default-value", fn(value) {
      Ok(ParentSetDefaultValue(value))
    }),
    component.on_attribute_change("placeholder", fn(value) {
      Ok(ParentSetPlaceholder(value))
    }),
    component.on_attribute_change("label", fn(value) {
      Ok(ParentSetLabel(value))
    }),
    component.on_attribute_change("empty-message", fn(value) {
      Ok(ParentSetEmptyMessage(value))
    }),
    component.form_associated(),
    component.on_connect(Connected),
    component.on_disconnect(Disconnected),
  ])
}

fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(
      options: [],
      value: "",
      controlled: False,
      query: "",
      editing: False,
      open: False,
      active: -1,
      placeholder: "",
      label: "",
      empty_message: default_empty_message,
    ),
    effect.none(),
  )
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ParentSetValue(value) -> #(
      Model(..model, value:, controlled: True),
      component.set_form_value(value),
    )
    ParentSetDefaultValue(value) ->
      case model.controlled {
        True -> #(model, effect.none())
        False -> #(Model(..model, value:), component.set_form_value(value))
      }
    ParentSetPlaceholder(placeholder) -> #(
      Model(..model, placeholder:),
      effect.none(),
    )
    ParentSetLabel(label) -> #(Model(..model, label:), effect.none())
    ParentSetEmptyMessage(empty_message) -> #(
      Model(..model, empty_message:),
      effect.none(),
    )
    OptionsChanged(options) -> {
      let model = Model(..model, options:)
      let count = list.length(filtered(model))
      let active = case model.active >= count {
        True -> count - 1
        False -> model.active
      }
      #(Model(..model, active:), effect.none())
    }

    UserTyped(query) -> {
      let model = Model(..model, query:, editing: True, open: True)
      let active = case filtered(model) {
        [] -> -1
        _ -> 0
      }
      show(Model(..model, active:))
    }
    UserPressedDown ->
      case model.open {
        False -> open(model, True)
        True -> move(model, model.active + 1)
      }
    UserPressedUp ->
      case model.open {
        False -> open(model, False)
        True ->
          case model.active < 0 {
            True -> move(model, -1)
            False -> move(model, model.active - 1)
          }
      }
    UserPressedHome -> move(model, 0)
    UserPressedEnd -> move(model, list.length(filtered(model)) - 1)
    UserPressedEnter ->
      case nth(filtered(model), model.active) {
        Ok(option) -> pick(model, option.value)
        Error(Nil) -> #(model, effect.none())
      }
    UserPressedEscape ->
      case model.open {
        True -> show(Model(..model, open: False, active: -1))
        False -> {
          let model = Model(..model, query: "", editing: False)
          case model.value {
            "" -> #(model, effect.none())
            _ -> pick(model, "")
          }
        }
      }
    UserClickedInput ->
      case model.open {
        True -> #(model, effect.none())
        False -> open(model, True)
      }
    UserClickedToggle ->
      case model.open {
        True -> #(
          Model(..model, open: False, active: -1),
          effect.batch([sync(False), focus_input()]),
        )
        False -> {
          let #(model, effects) = open(model, True)
          #(model, effect.batch([effects, focus_input()]))
        }
      }
    UserHoveredOption(index) -> #(Model(..model, active: index), effect.none())
    UserClickedOption(index) ->
      case nth(filtered(model), index) {
        Ok(option) -> pick(model, option.value)
        Error(Nil) -> #(model, effect.none())
      }
    UserPressedPointer -> #(model, effect.none())
    InputBlurred -> #(
      Model(..model, open: False, editing: False, query: "", active: -1),
      sync(False),
    )

    Connected -> #(model, effect.batch([watch_options(), sync(model.open)]))
    Disconnected -> #(model, teardown())
  }
}

/// Open the list with the selected option active (or the first/last one).
fn open(model: Model, forward: Bool) -> #(Model, Effect(Msg)) {
  let options = filtered(model)
  let selected =
    list.index_map(options, fn(option, index) { #(option, index) })
    |> list.find(fn(pair) { { pair.0 }.value == model.value })
  let active = case selected, options, forward {
    Ok(#(_, index)), _, _ -> index
    Error(Nil), [], _ -> -1
    Error(Nil), _, True -> 0
    Error(Nil), _, False -> list.length(options) - 1
  }
  show(Model(..model, open: True, active:))
}

/// Make `index` active, wrapping around the ends.
fn move(model: Model, index: Int) -> #(Model, Effect(Msg)) {
  let count = list.length(filtered(model))
  let active = case count {
    0 -> -1
    _ -> { index % count + count } % count
  }
  show(Model(..model, active:))
}

fn pick(model: Model, value: String) -> #(Model, Effect(Msg)) {
  let model = Model(..model, open: False, editing: False, query: "", active: -1)
  let emit = case value == model.value {
    True -> effect.none()
    False -> event.emit("change", json.object([#("value", json.string(value))]))
  }
  case model.controlled {
    True -> #(model, effect.batch([emit, sync(False)]))
    False -> #(
      Model(..model, value:),
      effect.batch([emit, component.set_form_value(value), sync(False)]),
    )
  }
}

fn show(model: Model) -> #(Model, Effect(Msg)) {
  #(model, sync(model.open))
}

fn nth(items: List(a), index: Int) -> Result(a, Nil) {
  case index < 0 {
    True -> Error(Nil)
    False -> list.drop(items, index) |> list.first
  }
}

/// The options matching what the user typed (all of them when they have not
/// typed anything).
@internal
pub fn filtered(model: Model) -> List(Item) {
  case model.editing, string.lowercase(model.query) {
    False, _ | True, "" -> model.options
    True, query ->
      list.filter(model.options, fn(option) {
        string.contains(string.lowercase(option.label), query)
      })
  }
}

/// The text in the input.
@internal
pub fn input_text(model: Model) -> String {
  case model.editing {
    True -> model.query
    False ->
      list.find(model.options, fn(option) { option.value == model.value })
      |> result.map(fn(option) { option.label })
      |> result.unwrap("")
  }
}

// EFFECTS ---------------------------------------------------------------------

fn sync(open: Bool) -> Effect(Msg) {
  use _, root <- effect.before_paint
  case
    overlay_dom.inner(root, ".ui-combobox-panel"),
    overlay_dom.inner(root, ".ui-combobox-control"),
    open
  {
    Ok(panel), Ok(control), True -> {
      overlay_position.start(
        control,
        panel,
        overlay_position.Options(
          placement: placement.BottomStart,
          gap: 4,
          equal_width: True,
        ),
      )
      case overlay_dom.inner(root, ".ui-combobox-option[data-active]") {
        Ok(option) -> overlay_dom.scroll_into_view(option)
        Error(Nil) -> Nil
      }
    }
    Ok(panel), _, _ -> overlay_position.stop(panel)
    _, _, _ -> Nil
  }
}

fn watch_options() -> Effect(Msg) {
  use dispatch, root <- effect.before_paint
  overlay_dom.observe(root, fn() {
    overlay_dom.light_all(root, ":scope > option")
    |> list.map(fn(node) {
      let label = overlay_dom.text(node)
      let value = case overlay_dom.has_attribute(node, "value") {
        True -> overlay_dom.attribute(node, "value")
        False -> label
      }
      Item(value:, label:)
    })
    |> OptionsChanged
    |> dispatch
  })
}

fn focus_input() -> Effect(Msg) {
  use _, root <- effect.before_paint
  case overlay_dom.inner(root, ".ui-combobox-input") {
    Ok(input) -> overlay_dom.focus(input)
    Error(Nil) -> Nil
  }
}

fn teardown() -> Effect(Msg) {
  use _, root <- effect.before_paint
  overlay_dom.unobserve(root)
  case overlay_dom.inner(root, ".ui-combobox-panel") {
    Ok(panel) -> overlay_position.stop(panel)
    Error(Nil) -> Nil
  }
}

// VIEW ------------------------------------------------------------------------

const listbox_id = "ui-combobox-listbox"

fn option_id(index: Int) -> String {
  "ui-combobox-option-" <> int.to_string(index)
}

fn view(model: Model) -> Element(Msg) {
  let options = filtered(model)
  let keep_focus =
    event.on("mousedown", decode.success(UserPressedPointer))
    |> event.prevent_default
  element.fragment([
    html.div([class("ui-combobox-control"), component.part("control")], [
      html.input([
        class("ui-combobox-input"),
        component.part("input"),
        attribute.type_("text"),
        attribute.role("combobox"),
        attribute.aria_autocomplete("list"),
        attribute.aria_expanded(model.open),
        attribute.aria_controls(listbox_id),
        case model.open && model.active >= 0 {
          True -> attribute.aria_activedescendant(option_id(model.active))
          False -> attribute.none()
        },
        case model.label {
          "" -> attribute.none()
          label -> attribute.aria_label(label)
        },
        attribute.placeholder(model.placeholder),
        attribute.value(input_text(model)),
        attribute.autocomplete("off"),
        attribute.spellcheck(False),
        event.on_input(UserTyped),
        on_keydown(model, list.length(options)),
        event.on_click(UserClickedInput),
        event.on_blur(InputBlurred),
      ]),
      html.button(
        [
          class("ui-combobox-toggle"),
          component.part("toggle"),
          attribute.type_("button"),
          attribute.tabindex(-1),
          attribute.aria_hidden(True),
          keep_focus,
          event.on_click(UserClickedToggle),
        ],
        [chevron()],
      ),
    ]),
    html.div(
      [
        class("ui-overlay ui-combobox-panel"),
        component.part("panel"),
        attribute.popover("manual"),
        attribute("data-state", case model.open {
          True -> "open"
          False -> "closed"
        }),
        keep_focus,
      ],
      [
        html.ul(
          [
            attribute.id(listbox_id),
            class("ui-combobox-listbox"),
            attribute.role("listbox"),
            case model.label {
              "" -> attribute.none()
              label -> attribute.aria_label(label)
            },
          ],
          list.index_map(options, fn(option, index) {
            view_option(model, option, index)
          }),
        ),
        case options {
          [] ->
            html.p([class("ui-combobox-empty"), attribute.role("status")], [
              html.text(model.empty_message),
            ])
          _ -> element.none()
        },
      ],
    ),
  ])
}

fn view_option(model: Model, option: Item, index: Int) -> Element(Msg) {
  let active = index == model.active
  let selected = option.value == model.value && model.value != ""
  html.li(
    [
      attribute.id(option_id(index)),
      class("ui-combobox-option"),
      component.part("option"),
      attribute.role("option"),
      attribute.aria_selected(active),
      case active {
        True -> attribute("data-active", "")
        False -> attribute.none()
      },
      case selected {
        True -> attribute("data-selected", "")
        False -> attribute.none()
      },
      event.on_mouse_enter(UserHoveredOption(index)),
      event.on_click(UserClickedOption(index)),
    ],
    [
      html.span(
        [class("ui-combobox-label")],
        highlight(option.label, case model.editing {
          True -> model.query
          False -> ""
        }),
      ),
      case selected {
        True -> check()
        False -> element.none()
      },
    ],
  )
}

/// Split `label` around the first case-insensitive match of `query`, with
/// the match in a `<mark>`.
@internal
pub fn highlight(label: String, query: String) -> List(Element(msg)) {
  let lower_query = string.lowercase(query)
  case lower_query, string.split_once(string.lowercase(label), lower_query) {
    "", _ | _, Error(Nil) -> [html.text(label)]
    _, Ok(#(before, _)) -> {
      let start = string.length(before)
      let length = string.length(lower_query)
      [
        text(string.slice(label, 0, start)),
        html.mark([class("ui-combobox-match")], [
          html.text(string.slice(label, start, length)),
        ]),
        text(string.drop_start(label, start + length)),
      ]
    }
  }
}

fn text(content: String) -> Element(msg) {
  case content {
    "" -> element.none()
    _ -> html.text(content)
  }
}

fn on_keydown(model: Model, count: Int) -> Attribute(Msg) {
  event.advanced("keydown", {
    use key <- decode.field("key", decode.string)
    let handle = fn(msg) {
      decode.success(event.handler(
        msg,
        prevent_default: True,
        stop_propagation: False,
      ))
    }
    case key {
      "ArrowDown" -> handle(UserPressedDown)
      "ArrowUp" -> handle(UserPressedUp)
      "Home" if model.open && count > 0 -> handle(UserPressedHome)
      "End" if model.open && count > 0 -> handle(UserPressedEnd)
      "Enter" if model.open && model.active >= 0 -> handle(UserPressedEnter)
      "Escape" if model.open || model.editing || model.value != "" ->
        handle(UserPressedEscape)
      _ ->
        decode.failure(
          event.handler(
            UserPressedPointer,
            prevent_default: False,
            stop_propagation: False,
          ),
          "handled key",
        )
    }
  })
}

fn chevron() -> Element(msg) {
  svg.svg(
    [
      attribute("viewBox", "0 0 16 16"),
      attribute("width", "16"),
      attribute("height", "16"),
      attribute("fill", "none"),
      attribute("stroke", "currentColor"),
      attribute("stroke-width", "1.75"),
      attribute("stroke-linecap", "round"),
      attribute("stroke-linejoin", "round"),
    ],
    [svg.path([attribute("d", "M4 6l4 4 4-4")])],
  )
}

fn check() -> Element(msg) {
  html.span([class("ui-combobox-check"), attribute.aria_hidden(True)], [
    svg.svg(
      [
        attribute("viewBox", "0 0 16 16"),
        attribute("width", "16"),
        attribute("height", "16"),
        attribute("fill", "none"),
        attribute("stroke", "currentColor"),
        attribute("stroke-width", "2"),
        attribute("stroke-linecap", "round"),
        attribute("stroke-linejoin", "round"),
      ],
      [svg.path([attribute("d", "M3.5 8.5l3 3 6-7")])],
    ),
  ])
}
