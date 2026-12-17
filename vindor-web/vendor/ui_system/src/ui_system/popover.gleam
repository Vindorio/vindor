//// Popover: a floating panel opened by a trigger, for content that is more
//// than a tooltip (a form, a card, a list of links). It sits in the top layer
//// next to the trigger, flips and shifts to stay on screen, and closes on an
//// outside click or Escape, which also returns focus to the trigger.
////
//// ```gleam
//// popover.popover(
////   [
////     popover.open(model.filters_open),
////     popover.anchor(popover.BottomLeft),
////     popover.on_change(UserToggledFilters),
////   ],
////   trigger: button.button([], [html.text("Filters")]),
////   content: html.p([], [html.text("Only show posts with replies")]),
//// )
//// ```
////
//// Controlled (lustre_ui's way): pass `open` (the `aria-expanded`
//// attribute); it then only opens or closes when you change `open`, and
//// `on_change` (detail `{open}`), `on_open` and `on_close` tell you what the
//// user asked for. Uncontrolled: leave `open` out (optionally `default_open`).
////
//// Call `register()` once in the browser before rendering it.

import gleam/dynamic/decode
import gleam/json
import gleam/result
import lustre
import lustre/attribute.{type Attribute, attribute, class}
import lustre/component
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import ui_system/internal/overlay_dom
import ui_system/internal/overlay_position
import ui_system/placement.{type Placement}

/// Where the panel sits around the trigger: a side, then where along it.
/// `BottomLeft` lines the panel's left edge up with the trigger's, below it;
/// `BottomMiddle` centres it.
pub type Anchor {
  TopLeft
  TopMiddle
  TopRight
  RightTop
  RightMiddle
  RightBottom
  BottomLeft
  BottomMiddle
  BottomRight
  LeftTop
  LeftMiddle
  LeftBottom
}

/// The custom element's tag name: `"lustre-ui-popover"`.
pub const name = "lustre-ui-popover"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Register `<lustre-ui-popover>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

/// A trigger and the content it opens. The trigger should be (or contain) a
/// button; it gets `aria-haspopup`, `aria-expanded` and `aria-controls`.
pub fn popover(
  attributes: List(Attribute(msg)),
  trigger trigger: Element(msg),
  content content: Element(msg),
) -> Element(msg) {
  element.element(name, [class("ui-popover"), ..attributes], [
    html.span([component.slot("trigger"), class("ui-popover-trigger")], [
      trigger,
    ]),
    html.div(
      [
        component.slot("content"),
        class("ui-popover-content"),
        attribute.role("dialog"),
      ],
      [content],
    ),
  ])
}

// ATTRIBUTES ------------------------------------------------------------------

/// Control whether the popover is open (the `aria-expanded` attribute).
/// Once set, the popover no longer opens or closes by itself: handle
/// `on_change` and pass the new value back.
pub fn open(is_open: Bool) -> Attribute(msg) {
  attribute("aria-expanded", overlay_dom.bool_string(is_open))
}

/// Whether an uncontrolled popover starts open.
pub fn default_open(is_open: Bool) -> Attribute(msg) {
  attribute("default-open", overlay_dom.bool_string(is_open))
}

/// Where the panel goes relative to the trigger, by lustre_ui's names.
/// Default `BottomMiddle`. Same as `placement` with our names.
pub fn anchor(direction: Anchor) -> Attribute(msg) {
  attribute("anchor", case direction {
    TopLeft -> "top-left"
    TopMiddle -> "top-middle"
    TopRight -> "top-right"
    RightTop -> "right-top"
    RightMiddle -> "right-middle"
    RightBottom -> "right-bottom"
    BottomLeft -> "bottom-left"
    BottomMiddle -> "bottom-middle"
    BottomRight -> "bottom-right"
    LeftTop -> "left-top"
    LeftMiddle -> "left-middle"
    LeftBottom -> "left-bottom"
  })
}

/// The placement an `anchor` stands for.
pub fn anchor_to_placement(direction: Anchor) -> Placement {
  case direction {
    TopLeft -> placement.TopStart
    TopMiddle -> placement.Top
    TopRight -> placement.TopEnd
    RightTop -> placement.RightStart
    RightMiddle -> placement.Right
    RightBottom -> placement.RightEnd
    BottomLeft -> placement.BottomStart
    BottomMiddle -> placement.Bottom
    BottomRight -> placement.BottomEnd
    LeftTop -> placement.LeftStart
    LeftMiddle -> placement.Left
    LeftBottom -> placement.LeftEnd
  }
}

fn parse_anchor(value: String) -> Result(Placement, Nil) {
  case value {
    "top-left" -> Ok(TopLeft)
    "top-middle" -> Ok(TopMiddle)
    "top-right" -> Ok(TopRight)
    "right-top" -> Ok(RightTop)
    "right-middle" -> Ok(RightMiddle)
    "right-bottom" -> Ok(RightBottom)
    "bottom-left" -> Ok(BottomLeft)
    "bottom-middle" -> Ok(BottomMiddle)
    "bottom-right" -> Ok(BottomRight)
    "left-top" -> Ok(LeftTop)
    "left-middle" -> Ok(LeftMiddle)
    "left-bottom" -> Ok(LeftBottom)
    _ -> Error(Nil)
  }
  |> result.map(anchor_to_placement)
}

/// Where the panel goes relative to the trigger. Default `Bottom`.
pub fn placement(placement: Placement) -> Attribute(msg) {
  attribute("placement", placement.to_string(placement))
}

/// The distance between trigger and panel, as any CSS length: sets the
/// `--gap` variable. Default `8px`.
pub fn gap(value: String) -> Attribute(msg) {
  attribute.style("--gap", value)
}

/// Make the panel at least as wide as the trigger.
pub fn equal_width() -> Attribute(msg) {
  attribute("equal-width", "")
}

/// The user asked to open (`True`) or close (`False`) the popover: by
/// clicking the trigger, clicking outside, or pressing Escape. The event's
/// detail is `{ open: Bool }`.
pub fn on_change(handler: fn(Bool) -> msg) -> Attribute(msg) {
  event.on(
    "change",
    overlay_dom.own_detail(decode.at(["open"], decode.bool))
      |> decode.map(handler),
  )
}

/// The user asked to open the popover.
pub fn on_open(handler: msg) -> Attribute(msg) {
  event.on("open", overlay_dom.own_detail(decode.success(handler)))
}

/// The user asked to close the popover.
pub fn on_close(handler: msg) -> Attribute(msg) {
  event.on("close", overlay_dom.own_detail(decode.success(handler)))
}

/// Another name for `on_change`.
pub fn on_open_change(handler: fn(Bool) -> msg) -> Attribute(msg) {
  on_change(handler)
}

// COMPONENT -------------------------------------------------------------------

@internal
pub type Model {
  Model(open: Bool, controlled: Bool, placement: Placement)
}

@internal
pub type Msg {
  ParentSetOpen(Bool)
  ParentSetDefaultOpen(Bool)
  ParentSetPlacement(Placement)
  /// `equal-width` was set or removed: the host's attribute says which.
  ParentChangedEqualWidth
  UserClickedTrigger
  UserPressedEscape
  UserDismissed(overlay_dom.Dismissal)
  SlotChanged
  Connected
  Disconnected
}

/// The Lustre app behind `<lustre-ui-popover>`, for tests and server rendering.
@internal
pub fn app() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("aria-expanded", fn(value) {
      Ok(ParentSetOpen(value == "true"))
    }),
    component.on_attribute_change("default-open", fn(value) {
      Ok(ParentSetDefaultOpen(value == "true"))
    }),
    component.on_attribute_change("placement", fn(value) {
      Ok(ParentSetPlacement(placement.parse(value, placement.Bottom)))
    }),
    component.on_attribute_change("anchor", fn(value) {
      parse_anchor(value) |> result.map(ParentSetPlacement)
    }),
    component.on_attribute_change("equal-width", fn(_) {
      Ok(ParentChangedEqualWidth)
    }),
    component.on_connect(Connected),
    component.on_disconnect(Disconnected),
  ])
}

fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(open: False, controlled: False, placement: placement.Bottom),
    effect.none(),
  )
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ParentSetOpen(open) -> {
      let model = Model(..model, open:, controlled: True)
      #(model, sync(model))
    }
    ParentSetDefaultOpen(open) ->
      case model.controlled {
        True -> #(model, effect.none())
        False -> {
          let model = Model(..model, open:)
          #(model, sync(model))
        }
      }
    ParentSetPlacement(placement) -> {
      let model = Model(..model, placement:)
      #(model, sync(model))
    }
    ParentChangedEqualWidth -> #(model, sync(model))
    UserClickedTrigger -> request(model, !model.open)
    UserPressedEscape | UserDismissed(overlay_dom.Escape) ->
      case model.open {
        True -> {
          let #(model, effects) = request(model, False)
          #(model, effect.batch([effects, focus_trigger()]))
        }
        False -> #(model, effect.none())
      }
    UserDismissed(overlay_dom.Outside) ->
      case model.open {
        True -> request(model, False)
        False -> #(model, effect.none())
      }
    SlotChanged | Connected -> #(model, sync(model))
    Disconnected -> #(model, teardown())
  }
}

/// Ask for a new open state: always tell the parent, and only change our own
/// state when uncontrolled.
fn request(model: Model, open: Bool) -> #(Model, Effect(Msg)) {
  case open == model.open {
    True -> #(model, effect.none())
    False -> {
      let emit = emit(open)
      case model.controlled {
        True -> #(model, emit)
        False -> {
          let model = Model(..model, open:)
          #(model, effect.batch([emit, sync(model)]))
        }
      }
    }
  }
}

// EFFECTS ---------------------------------------------------------------------

fn emit(open: Bool) -> Effect(Msg) {
  effect.batch([
    event.emit("change", json.object([#("open", json.bool(open))])),
    case open {
      True -> event.emit("open", json.null())
      False -> event.emit("close", json.null())
    },
  ])
}

/// Bring the DOM in line with the model: ARIA on the trigger, the panel shown
/// and positioned (or hidden), and the dismiss layer.
fn sync(model: Model) -> Effect(Msg) {
  use dispatch, root <- effect.before_paint
  let content_id =
    overlay_dom.slotted(root, "content")
    |> result.map(overlay_dom.ensure_id(_, "ui-popover-content"))
  let trigger = overlay_dom.trigger(root)
  case trigger {
    Ok(node) ->
      overlay_dom.set_attributes(node, [
        #("aria-haspopup", Ok("dialog")),
        #("aria-expanded", Ok(overlay_dom.bool_string(model.open))),
        #("aria-controls", content_id),
      ])
    Error(Nil) -> Nil
  }
  case overlay_dom.inner(root, ".ui-popover-panel"), trigger, model.open {
    Ok(panel), Ok(anchor), True -> {
      overlay_position.start(
        anchor,
        panel,
        overlay_position.Options(
          placement: model.placement,
          // Read from the panel's `column-gap: var(--gap)`.
          gap: -1,
          equal_width: overlay_dom.host_has_attribute(root, "equal-width"),
        ),
      )
      overlay_dom.push_layer(
        root,
        outside: True,
        escape: True,
        dismiss: fn(reason) { dispatch(UserDismissed(reason)) },
      )
    }
    Ok(panel), _, _ -> {
      overlay_position.stop(panel)
      overlay_dom.remove_layer(root)
    }
    Error(Nil), _, _ -> overlay_dom.remove_layer(root)
  }
}

fn teardown() -> Effect(Msg) {
  use _, root <- effect.before_paint
  overlay_dom.remove_layer(root)
  case overlay_dom.inner(root, ".ui-popover-panel") {
    Ok(panel) -> overlay_position.stop(panel)
    Error(Nil) -> Nil
  }
}

fn focus_trigger() -> Effect(Msg) {
  use _, root <- effect.before_paint
  case overlay_dom.trigger(root) {
    Ok(node) -> overlay_dom.focus(node)
    Error(Nil) -> Nil
  }
}

// VIEW ------------------------------------------------------------------------

fn view(model: Model) -> Element(Msg) {
  element.fragment([
    component.named_slot(
      "trigger",
      [
        event.on_click(UserClickedTrigger),
        on_escape(model.open),
        event.on("slotchange", decode.success(SlotChanged)),
      ],
      [],
    ),
    html.div(
      [
        class("ui-overlay ui-popover-panel"),
        component.part("panel"),
        attribute.popover("manual"),
        attribute("data-state", state(model.open)),
        on_escape(model.open),
      ],
      [
        component.named_slot(
          "content",
          [event.on("slotchange", decode.success(SlotChanged))],
          [],
        ),
      ],
    ),
  ])
}

fn state(open: Bool) -> String {
  case open {
    True -> "open"
    False -> "closed"
  }
}

/// Escape while focus is in the trigger or the panel. Ignores an Escape a
/// nested widget already handled.
fn on_escape(open: Bool) -> Attribute(Msg) {
  event.advanced("keydown", {
    use key <- decode.field("key", decode.string)
    use handled <- decode.optional_field("defaultPrevented", False, decode.bool)
    let handler =
      event.handler(
        UserPressedEscape,
        prevent_default: True,
        stop_propagation: False,
      )
    case key, open, handled {
      "Escape", True, False -> decode.success(handler)
      _, _, _ -> decode.failure(handler, "Escape")
    }
  })
}
