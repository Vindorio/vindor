//// Tooltip: a short label shown next to a control on hover (after a delay)
//// or keyboard focus (at once). It is an inverted ink chip with a small
//// arrow, linked to the trigger with `aria-describedby`, and Escape hides it.
////
//// lustre_ui's way (from its headless rewrite):
////
//// ```gleam
//// tooltip.view(
////   [tooltip.side(tooltip.Bottom), tooltip.delay(300)],
////   popover: tooltip.popover([], [html.text("Repost")]),
////   trigger: tooltip.trigger([], [
////     button.button([button.icon(), attribute.aria_label("Repost")], [icon]),
////   ]),
//// )
//// ```
////
//// Or ours: `tooltip.tooltip(attributes, trigger: element, content: [...])`.
////
//// Keep the content to a few words of plain text: a tooltip is not
//// focusable and its content is read as a description. For anything
//// interactive, use `ui_system/popover`. The trigger should be focusable.
////
//// Events: `tooltip:change` (detail: the wanted open state) and
//// `tooltip/trigger:activate` / `tooltip/trigger:dismiss` when the tooltip
//// wants to show or hide.
////
//// Call `register()` once in the browser before rendering it.

import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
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

/// The custom element's tag name: `"lustre-ui-tooltip"`.
pub const name = "lustre-ui-tooltip"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Register `<lustre-ui-tooltip>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

/// A trigger and the tooltip that describes it.
pub fn tooltip(
  attributes: List(Attribute(msg)),
  trigger trigger: Element(msg),
  content content: List(Element(msg)),
) -> Element(msg) {
  element.element(name, [class("ui-tooltip"), ..attributes], [
    html.span([component.slot("trigger"), class("ui-tooltip-trigger")], [
      trigger,
    ]),
    html.span(
      [
        component.slot("content"),
        class("ui-tooltip-content"),
        attribute.role("tooltip"),
      ],
      content,
    ),
  ])
}

// LUSTRE_UI CONSTRUCTORS ------------------------------------------------------

/// The tooltip's content, for `view`.
pub opaque type Popover(msg) {
  Popover(attributes: List(Attribute(msg)), children: List(Element(msg)))
}

/// The element the tooltip describes, for `view`.
pub opaque type Trigger(msg) {
  Trigger(attributes: List(Attribute(msg)), children: List(Element(msg)))
}

/// A `<lustre-ui-tooltip>` built lustre_ui's way. The attributes of
/// `popover` and `trigger` (`side`, `offset`, `delay`, `on_activate`, ...)
/// are applied to the `<lustre-ui-tooltip>` element, where this
/// implementation reads them.
pub fn view(
  attributes: List(Attribute(msg)),
  popover popover: Popover(msg),
  trigger trigger: Trigger(msg),
) -> Element(msg) {
  element.element(
    name,
    list.flatten([
      [class("ui-tooltip")],
      attributes,
      trigger.attributes,
      popover.attributes,
    ]),
    [
      html.span(
        [component.slot("trigger"), class("ui-tooltip-trigger")],
        trigger.children,
      ),
      html.span(
        [
          component.slot("content"),
          class("ui-tooltip-content"),
          attribute.role("tooltip"),
        ],
        popover.children,
      ),
    ],
  )
}

/// The tooltip's content: a few words of plain text.
pub fn popover(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Popover(msg) {
  Popover(attributes:, children:)
}

/// The element the tooltip describes. It should be focusable.
pub fn trigger(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> Trigger(msg) {
  Trigger(attributes:, children:)
}

// ATTRIBUTES ------------------------------------------------------------------

/// Which side of the trigger the tooltip goes on.
pub type Side {
  Top
  Right
  Bottom
  Left
}

/// How the tooltip lines up along that side.
pub type Alignment {
  Start
  Centre
  End
}

/// Which side of the trigger the tooltip prefers. Default `Top`; it flips
/// when there is no room.
pub fn side(side: Side) -> Attribute(msg) {
  attribute("side", side_name(side))
}

/// How the tooltip lines up with the trigger. Default `Centre`.
pub fn align(align: Alignment) -> Attribute(msg) {
  attribute("align", align_name(align))
}

/// How long the pointer must rest on the trigger before the tooltip opens,
/// in ms. Default 400. Keyboard focus opens it at once.
pub fn delay(ms: Int) -> Attribute(msg) {
  attribute("delay", int.to_string(ms))
}

/// How long the tooltip stays after the pointer leaves, in ms. Default 0.
pub fn close_delay(ms: Int) -> Attribute(msg) {
  attribute("close-delay", int.to_string(ms))
}

/// Distance from the trigger in px. Default 6.
pub fn offset(value: Float) -> Attribute(msg) {
  attribute("offset", float.to_string(value))
}

/// `offset` in whole pixels.
pub fn gap(px: Int) -> Attribute(msg) {
  attribute("offset", int.to_string(px))
}

/// Control whether the tooltip shows. Once set, hover and focus only report
/// through `on_open_change`.
pub fn open(is_open: Bool) -> Attribute(msg) {
  attribute("open", overlay_dom.bool_string(is_open))
}

/// Whether an uncontrolled tooltip starts shown.
pub fn default_open(is_open: Bool) -> Attribute(msg) {
  attribute("default-open", overlay_dom.bool_string(is_open))
}

/// The tooltip wants to show (`True`) or hide (`False`).
pub fn on_open_change(handler: fn(Bool) -> msg) -> Attribute(msg) {
  event.on(
    change_event,
    overlay_dom.own_detail(decode.bool) |> decode.map(handler),
  )
}

/// The tooltip wants to show: the pointer rested on the trigger or it got
/// focus.
pub fn on_activate(handler: msg) -> Attribute(msg) {
  event.on(activate_event, overlay_dom.own_detail(decode.success(handler)))
}

/// The tooltip wants to hide: the pointer left, focus moved, the trigger
/// was pressed or Escape was.
pub fn on_dismiss(handler: msg) -> Attribute(msg) {
  event.on(dismiss_event, overlay_dom.own_detail(decode.success(handler)))
}

const change_event = "tooltip:change"

const activate_event = "tooltip/trigger:activate"

const dismiss_event = "tooltip/trigger:dismiss"

/// `"top"`, `"right"`, `"bottom"` or `"left"`.
pub fn side_name(side: Side) -> String {
  case side {
    Top -> "top"
    Right -> "right"
    Bottom -> "bottom"
    Left -> "left"
  }
}

/// `"start"`, `"center"` or `"end"`.
pub fn align_name(align: Alignment) -> String {
  case align {
    Start -> "start"
    Centre -> "center"
    End -> "end"
  }
}

/// The placement for a side and alignment.
pub fn to_placement(side: Side, align: Alignment) -> Placement {
  case side, align {
    Top, Start -> placement.TopStart
    Top, Centre -> placement.Top
    Top, End -> placement.TopEnd
    Right, Start -> placement.RightStart
    Right, Centre -> placement.Right
    Right, End -> placement.RightEnd
    Bottom, Start -> placement.BottomStart
    Bottom, Centre -> placement.Bottom
    Bottom, End -> placement.BottomEnd
    Left, Start -> placement.LeftStart
    Left, Centre -> placement.Left
    Left, End -> placement.LeftEnd
  }
}

fn parse_side(name: String) -> Side {
  case name {
    "right" -> Right
    "bottom" -> Bottom
    "left" -> Left
    _ -> Top
  }
}

fn parse_align(name: String) -> Alignment {
  case name {
    "start" -> Start
    "end" -> End
    _ -> Centre
  }
}

// COMPONENT -------------------------------------------------------------------

/// The open delay when `delay` is not set, in ms.
pub const default_delay = 400

/// The gap when `offset` is not set, in px.
pub const default_gap = 6

@internal
pub type Model {
  Model(
    open: Bool,
    controlled: Bool,
    side: Side,
    align: Alignment,
    delay: Int,
    close_delay: Int,
    gap: Int,
    hovering: Bool,
    focused: Bool,
    /// Pressing the trigger or Escape hides the tooltip until the pointer
    /// leaves or focus moves.
    suppressed: Bool,
    /// Bumped for every scheduled change, so a stale timer does nothing.
    timer: Int,
  )
}

@internal
pub type Msg {
  ParentSetOpen(Bool)
  ParentSetDefaultOpen(Bool)
  ParentSetSide(Side)
  ParentSetAlign(Alignment)
  ParentSetDelay(Int)
  ParentSetCloseDelay(Int)
  ParentSetGap(Int)
  PointerEntered
  PointerLeft
  TriggerFocused
  TriggerBlurred
  TriggerPressed
  UserPressedEscape
  UserDismissed(overlay_dom.Dismissal)
  TimerFired(Int)
  SlotChanged
  Connected
  Disconnected
}

/// The Lustre app behind `<lustre-ui-tooltip>`, for tests.
@internal
pub fn app() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, render, [
    component.on_attribute_change("open", fn(value) {
      Ok(ParentSetOpen(value == "true"))
    }),
    component.on_attribute_change("default-open", fn(value) {
      Ok(ParentSetDefaultOpen(value == "true"))
    }),
    component.on_attribute_change("side", fn(value) {
      Ok(ParentSetSide(parse_side(value)))
    }),
    component.on_attribute_change("align", fn(value) {
      Ok(ParentSetAlign(parse_align(value)))
    }),
    component.on_attribute_change("delay", fn(value) {
      Ok(ParentSetDelay(int.parse(value) |> result.unwrap(default_delay)))
    }),
    component.on_attribute_change("close-delay", fn(value) {
      Ok(ParentSetCloseDelay(int.parse(value) |> result.unwrap(0)))
    }),
    component.on_attribute_change("offset", fn(value) {
      Ok(ParentSetGap(parse_px(value)))
    }),
    component.on_connect(Connected),
    component.on_disconnect(Disconnected),
  ])
}

/// A whole number of pixels from `"6"` or `"6.5"`; the default for anything
/// else.
fn parse_px(value: String) -> Int {
  case int.parse(value), float.parse(value) {
    Ok(px), _ -> int.max(px, 0)
    _, Ok(px) -> int.max(float.round(px), 0)
    _, _ -> default_gap
  }
}

fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(
      open: False,
      controlled: False,
      side: Top,
      align: Centre,
      delay: default_delay,
      close_delay: 0,
      gap: default_gap,
      hovering: False,
      focused: False,
      suppressed: False,
      timer: 0,
    ),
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
    ParentSetDefaultOpen(_) if model.controlled -> #(model, effect.none())
    ParentSetDefaultOpen(open) -> resync(Model(..model, open:))
    ParentSetSide(side) -> resync(Model(..model, side:))
    ParentSetAlign(align) -> resync(Model(..model, align:))
    ParentSetGap(gap) -> resync(Model(..model, gap:))
    ParentSetDelay(delay) -> #(Model(..model, delay:), effect.none())
    ParentSetCloseDelay(close_delay) -> #(
      Model(..model, close_delay:),
      effect.none(),
    )

    PointerEntered -> {
      let model = Model(..model, hovering: True)
      case model.suppressed {
        True -> #(model, effect.none())
        False -> schedule(model, True, model.delay)
      }
    }
    PointerLeft -> {
      let model = Model(..model, hovering: False, suppressed: False)
      case model.focused {
        True -> #(model, effect.none())
        False -> schedule(model, False, model.close_delay)
      }
    }
    TriggerFocused -> {
      let model = Model(..model, focused: True)
      case model.suppressed {
        True -> #(model, effect.none())
        False -> request(cancel(model), True)
      }
    }
    TriggerBlurred -> {
      let model = Model(..model, focused: False, suppressed: False)
      case model.hovering {
        True -> #(model, effect.none())
        False -> request(cancel(model), False)
      }
    }
    TriggerPressed | UserPressedEscape | UserDismissed(_) ->
      request(cancel(Model(..model, suppressed: True)), False)

    TimerFired(timer) if timer == model.timer -> {
      let want = { model.hovering || model.focused } && !model.suppressed
      request(model, want)
    }
    TimerFired(_) -> #(model, effect.none())

    SlotChanged -> #(model, sync(model))
    Connected -> #(model, effect.batch([sync(model), listen_hover()]))
    Disconnected -> #(cancel(model), teardown())
  }
}

fn resync(model: Model) -> #(Model, Effect(Msg)) {
  #(model, sync(model))
}

/// Forget any scheduled change.
fn cancel(model: Model) -> Model {
  Model(..model, timer: model.timer + 1)
}

/// Open or close after `ms`; at once when `ms` is 0.
fn schedule(model: Model, open: Bool, ms: Int) -> #(Model, Effect(Msg)) {
  let model = cancel(model)
  case ms <= 0 || open == model.open {
    True -> request(model, open)
    False -> {
      let timer = model.timer
      #(
        model,
        effect.from(fn(dispatch) {
          overlay_dom.after(ms, fn() { dispatch(TimerFired(timer)) })
        }),
      )
    }
  }
}

fn request(model: Model, open: Bool) -> #(Model, Effect(Msg)) {
  case open == model.open {
    True -> #(model, effect.none())
    False -> {
      let emit =
        effect.batch([
          event.emit(change_event, json.bool(open)),
          case open {
            True -> event.emit(activate_event, json.null())
            False -> event.emit(dismiss_event, json.null())
          },
        ])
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

fn sync(model: Model) -> Effect(Msg) {
  use dispatch, root <- effect.before_paint
  let content_id =
    overlay_dom.slotted(root, "content")
    |> result.map(overlay_dom.ensure_id(_, "ui-tooltip"))
  let trigger = overlay_dom.trigger(root)
  case trigger {
    Ok(node) ->
      overlay_dom.set_attributes(node, [#("aria-describedby", content_id)])
    Error(Nil) -> Nil
  }
  case overlay_dom.inner(root, ".ui-tooltip-panel"), trigger, model.open {
    Ok(panel), Ok(anchor), True -> {
      overlay_position.start(
        anchor,
        panel,
        overlay_position.Options(
          placement: to_placement(model.side, model.align),
          gap: model.gap,
          equal_width: False,
        ),
      )
      overlay_dom.push_layer(
        root,
        outside: False,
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

fn listen_hover() -> Effect(Msg) {
  use dispatch, root <- effect.before_paint
  overlay_dom.listen_hover(root, fn() { dispatch(PointerEntered) }, fn() {
    dispatch(PointerLeft)
  })
}

fn teardown() -> Effect(Msg) {
  use _, root <- effect.before_paint
  overlay_dom.remove_layer(root)
  overlay_dom.unlisten_hover(root)
  case overlay_dom.inner(root, ".ui-tooltip-panel") {
    Ok(panel) -> overlay_position.stop(panel)
    Error(Nil) -> Nil
  }
}

// VIEW ------------------------------------------------------------------------

fn render(model: Model) -> Element(Msg) {
  element.fragment([
    component.named_slot(
      "trigger",
      [
        event.on("focusin", decode.success(TriggerFocused)),
        event.on("focusout", decode.success(TriggerBlurred)),
        event.on("pointerdown", decode.success(TriggerPressed)),
        on_escape(model.open),
        event.on("slotchange", decode.success(SlotChanged)),
      ],
      [],
    ),
    html.div(
      [
        class("ui-overlay ui-tooltip-panel"),
        component.part("tooltip"),
        attribute.popover("manual"),
        attribute("data-state", case model.open {
          True -> "open"
          False -> "closed"
        }),
      ],
      [
        component.named_slot(
          "content",
          [event.on("slotchange", decode.success(SlotChanged))],
          [],
        ),
        html.span(
          [
            class("ui-tooltip-arrow"),
            component.part("arrow"),
            attribute.aria_hidden(True),
          ],
          [],
        ),
      ],
    ),
  ])
}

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
