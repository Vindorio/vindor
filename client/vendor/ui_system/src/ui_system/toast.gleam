//// Toasts: short notices in the bottom-left corner that go away by
//// themselves. Put one `lustre-ui-toaster` on the page and push toasts at it from
//// anywhere with an `Effect`, so your model doesn't hold them:
////
//// ```gleam
//// // once, at startup
//// let assert Ok(_) = toast.register()
////
//// // in your view, once
//// toast.toaster([])
////
//// // in update
//// UserSavedPost -> #(model, toast.push(toast.new("Post saved")))
//// UserHitError(error) -> #(
////   model,
////   toast.push(Toast(..toast.new("Couldn't save"), description: error, variant: toast.Danger)),
//// )
//// ```
////
//// `push` sends a `ui-toast` event on `window` that every toaster on the page
//// picks up. To drive the toaster from your view instead, pass the list with
//// `toast.toasts([...])`: each toast whose `id` it hasn't seen before is
//// shown once, so the list can just grow.
////
//// Toasts stack with the newest at the bottom, are announced politely
//// (`role="status"`), close after `duration` ms (3000 by default; 0 keeps
//// them until dismissed) and wait while the pointer or focus is on them.

import gleam/dynamic/decode.{type Decoder}
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/set.{type Set}
import lustre
import lustre/attribute.{type Attribute, attribute, class}
import lustre/component
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/keyed
import lustre/element/svg
import lustre/event
import ui_system/internal/motion_dom

/// The custom element's tag name: `"lustre-ui-toaster"`.
pub const name = "lustre-ui-toaster"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Define `<lustre-ui-toaster>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(component(), name)
  }
}

// TOASTS ----------------------------------------------------------------------

pub type Variant {
  Default
  Success
  Warning
  Danger
}

/// One notice. An empty `id` gets a fresh one; pushing a toast with the id of
/// one on screen replaces it. An empty `description` shows the title alone.
pub type Toast {
  Toast(
    id: String,
    title: String,
    description: String,
    variant: Variant,
    /// Milliseconds before it closes by itself; 0 keeps it until dismissed.
    duration: Int,
  )
}

/// A default toast with a title, shown for 3 seconds.
pub fn new(title: String) -> Toast {
  Toast(id: "", title:, description: "", variant: Default, duration: 3000)
}

/// Show a toast in every toaster on the page.
pub fn push(toast: Toast) -> Effect(msg) {
  use _ <- effect.from
  motion_dom.send_window_event(push_event, json.to_string(to_json(toast)))
}

/// Close the toast with this id.
pub fn dismiss(id: String) -> Effect(msg) {
  use _ <- effect.from
  motion_dom.send_window_event(
    dismiss_event,
    json.to_string(json.object([#("id", json.string(id))])),
  )
}

const push_event = "ui-toast"

const dismiss_event = "ui-toast-dismiss"

/// `"default"`, `"success"`, `"warning"` or `"danger"`.
pub fn variant_name(variant: Variant) -> String {
  case variant {
    Default -> "default"
    Success -> "success"
    Warning -> "warning"
    Danger -> "danger"
  }
}

fn variant_from_name(name: String) -> Variant {
  case name {
    "success" -> Success
    "warning" -> Warning
    "danger" -> Danger
    _ -> Default
  }
}

fn to_json(toast: Toast) -> Json {
  json.object([
    #("id", json.string(toast.id)),
    #("title", json.string(toast.title)),
    #("description", json.string(toast.description)),
    #("variant", json.string(variant_name(toast.variant))),
    #("duration", json.int(toast.duration)),
  ])
}

fn decoder() -> Decoder(Toast) {
  use id <- decode.optional_field("id", "", decode.string)
  use title <- decode.field("title", decode.string)
  use description <- decode.optional_field("description", "", decode.string)
  use variant <- decode.optional_field("variant", "default", decode.string)
  use duration <- decode.optional_field("duration", 3000, decode.int)
  decode.success(Toast(
    id:,
    title:,
    description:,
    variant: variant_from_name(variant),
    duration:,
  ))
}

// ELEMENT ---------------------------------------------------------------------

/// The region toasts appear in, fixed to the bottom-left corner.
pub fn toaster(attributes: List(Attribute(msg))) -> Element(msg) {
  element.element(name, [class("ui-toaster"), ..attributes], [])
}

/// Show these toasts: each one whose `id` the toaster hasn't seen yet
/// appears once. Give every toast an id.
pub fn toasts(toasts: List(Toast)) -> Attribute(msg) {
  attribute.property("toasts", json.array(toasts, to_json))
}

/// The region's accessible name. Default "Notifications".
pub fn label(text: String) -> Attribute(msg) {
  attribute("label", text)
}

// COMPONENT -------------------------------------------------------------------

@internal
pub type Item {
  Item(
    id: String,
    toast: Toast,
    /// Milliseconds left on the timer when it last started or paused.
    remaining: Float,
    started_at: Float,
    /// Bumped whenever the timer restarts, so stale timeouts are ignored.
    generation: Int,
    leaving: Bool,
  )
}

@internal
pub type Model {
  Model(
    items: List(Item),
    seen: Set(String),
    next_id: Int,
    hovered: Bool,
    focused: Bool,
    label: String,
  )
}

@internal
pub type Msg {
  Connected
  Disconnected
  LabelChanged(String)
  ToastsSet(List(Toast))
  Pushed(toast: Toast, now: Float)
  DismissRequested(id: String)
  Expired(id: String, generation: Int)
  Removed(id: String)
  HoverChanged(hovered: Bool, now: Float)
  FocusChanged(focused: Bool, now: Float)
}

/// How long a dismissed toast takes to fade out before it is removed.
const leave_ms = 200

@internal
pub fn component() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("label", fn(text) { Ok(LabelChanged(text)) }),
    component.on_property_change(
      "toasts",
      decode.list(decoder()) |> decode.map(ToastsSet),
    ),
    component.on_connect(Connected),
    component.on_disconnect(Disconnected),
  ])
}

@internal
pub fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(
      items: [],
      seen: set.new(),
      next_id: 1,
      hovered: False,
      focused: False,
      label: "Notifications",
    ),
    effect.none(),
  )
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    Connected -> #(model, listen())
    Disconnected -> #(model, {
      use _, root <- effect.before_paint
      motion_dom.unlisten_window(root, push_event)
      motion_dom.unlisten_window(root, dismiss_event)
    })
    LabelChanged(label) -> #(Model(..model, label:), effect.none())

    ToastsSet(toasts) -> {
      let new =
        list.filter(toasts, fn(toast) { !set.contains(model.seen, toast.id) })
      let seen =
        list.fold(new, model.seen, fn(seen, toast) {
          set.insert(seen, toast.id)
        })
      #(Model(..model, seen:), case new {
        [] -> effect.none()
        _ -> {
          use dispatch <- effect.from
          let now = motion_dom.now()
          list.each(new, fn(toast) { dispatch(Pushed(toast, now)) })
        }
      })
    }

    Pushed(toast:, now:) -> push_item(model, toast, now)

    DismissRequested(id) -> leave(model, id)
    Expired(id:, generation:) ->
      case list.find(model.items, fn(item) { item.id == id }) {
        Ok(item) if item.generation == generation && !item.leaving ->
          leave(model, id)
        _ -> #(model, effect.none())
      }
    Removed(id) -> #(
      Model(
        ..model,
        items: list.filter(model.items, fn(item) { item.id != id }),
      ),
      effect.none(),
    )

    HoverChanged(hovered:, now:) ->
      pause_or_resume(model, Model(..model, hovered:), now)
    FocusChanged(focused:, now:) ->
      pause_or_resume(model, Model(..model, focused:), now)
  }
}

fn listen() -> Effect(Msg) {
  use dispatch, root <- effect.before_paint
  motion_dom.listen_window(root, push_event, fn(detail, now) {
    case decode.run(detail, decoder()) {
      Ok(toast) -> dispatch(Pushed(toast, now))
      Error(_) -> Nil
    }
  })
  motion_dom.listen_window(root, dismiss_event, fn(detail, _) {
    case decode.run(detail, decode.at(["id"], decode.string)) {
      Ok(id) -> dispatch(DismissRequested(id))
      Error(_) -> Nil
    }
  })
}

fn paused(model: Model) -> Bool {
  model.hovered || model.focused
}

fn push_item(model: Model, toast: Toast, now: Float) -> #(Model, Effect(Msg)) {
  let #(id, next_id) = case toast.id {
    "" -> #("toast-" <> int.to_string(model.next_id), model.next_id + 1)
    id -> #(id, model.next_id)
  }
  let generation = case list.find(model.items, fn(item) { item.id == id }) {
    Ok(old) -> old.generation + 1
    Error(_) -> 0
  }
  let item =
    Item(
      id:,
      toast: Toast(..toast, id:),
      remaining: int.to_float(toast.duration),
      started_at: now,
      generation:,
      leaving: False,
    )
  let items = case list.any(model.items, fn(old) { old.id == id }) {
    True ->
      list.map(model.items, fn(old) {
        case old.id == id {
          True -> item
          False -> old
        }
      })
    False -> list.append(model.items, [item])
  }
  let model = Model(..model, items:, next_id:)
  case paused(model) {
    True -> #(model, effect.none())
    False -> #(model, start_timer(item))
  }
}

fn start_timer(item: Item) -> Effect(Msg) {
  case item.toast.duration > 0 && !item.leaving {
    False -> effect.none()
    True -> {
      use dispatch <- effect.from
      let ms = int.max(0, float.truncate(float.ceiling(item.remaining)))
      use <- motion_dom.after(ms)
      dispatch(Expired(id: item.id, generation: item.generation))
    }
  }
}

fn leave(model: Model, id: String) -> #(Model, Effect(Msg)) {
  let items =
    list.map(model.items, fn(item) {
      case item.id == id {
        True -> Item(..item, leaving: True)
        False -> item
      }
    })
  #(Model(..model, items:), {
    use dispatch <- effect.from
    use <- motion_dom.after(leave_ms)
    dispatch(Removed(id))
  })
}

/// Pause every timer when the pointer or focus arrives, restart them with
/// what was left when both have gone.
fn pause_or_resume(
  before: Model,
  after: Model,
  now: Float,
) -> #(Model, Effect(Msg)) {
  case paused(before), paused(after) {
    False, True -> {
      let items =
        list.map(after.items, fn(item) {
          Item(
            ..item,
            remaining: item.remaining -. { now -. item.started_at },
            generation: item.generation + 1,
          )
        })
      #(Model(..after, items:), effect.none())
    }
    True, False -> {
      let items =
        list.map(after.items, fn(item) {
          Item(..item, started_at: now, generation: item.generation + 1)
        })
      #(Model(..after, items:), effect.batch(list.map(items, start_timer)))
    }
    _, _ -> #(after, effect.none())
  }
}

// VIEW ------------------------------------------------------------------------

@internal
pub fn view(model: Model) -> Element(Msg) {
  html.div(
    [
      class("ui-toaster-region"),
      component.part("region"),
      attribute.role("status"),
      attribute.aria_live("polite"),
      attribute.aria_label(model.label),
    ],
    [
      keyed.ol(
        [
          class("ui-toaster-list"),
          component.part("list"),
          event.on("mouseenter", time(HoverChanged(True, _))),
          event.on("mouseleave", time(HoverChanged(False, _))),
          event.on("focusin", time(FocusChanged(True, _))),
          event.on("focusout", time(FocusChanged(False, _))),
        ],
        list.map(model.items, fn(item) { #(item.id, view_toast(item)) }),
      ),
    ],
  )
}

fn time(to_msg: fn(Float) -> Msg) -> Decoder(Msg) {
  use now <- decode.optional_field("timeStamp", 0.0, number())
  decode.success(to_msg(now))
}

fn number() -> Decoder(Float) {
  decode.one_of(decode.float, [decode.int |> decode.map(int.to_float)])
}

fn view_toast(item: Item) -> Element(Msg) {
  let variant = item.toast.variant
  html.li(
    [
      class("ui-toast"),
      class("ui-toast-" <> variant_name(variant)),
      role_class(variant),
      component.part("toast"),
      attribute.data("leaving", case item.leaving {
        True -> "true"
        False -> "false"
      }),
    ],
    [
      icon(variant),
      html.div([class("ui-toast-text")], [
        html.p([class("ui-toast-title")], [html.text(item.toast.title)]),
        case item.toast.description {
          "" -> element.none()
          description ->
            html.p([class("ui-toast-description")], [html.text(description)])
        },
      ]),
      html.button(
        [
          class("ui-toast-dismiss"),
          attribute.type_("button"),
          attribute.aria_label("Dismiss"),
          event.on_click(DismissRequested(item.id)),
        ],
        [glyph("M6 6l12 12M18 6L6 18")],
      ),
    ],
  )
}

fn role_class(variant: Variant) -> Attribute(Msg) {
  case variant {
    Default -> attribute.none()
    Success -> class("ui-role-success")
    Warning -> class("ui-role-warning")
    Danger -> class("ui-role-danger")
  }
}

fn icon(variant: Variant) -> Element(Msg) {
  case variant {
    Default -> element.none()
    Success ->
      html.span([class("ui-toast-icon")], [glyph("M5 12.5l4.5 4.5L19 7.5")])
    Warning ->
      html.span([class("ui-toast-icon")], [
        glyph("M12 4l9 16H3zM12 10v4M12 17.5v.01"),
      ])
    Danger ->
      html.span([class("ui-toast-icon")], [
        glyph("M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 8v5M12 16.5v.01"),
      ])
  }
}

fn glyph(path: String) -> Element(Msg) {
  svg.svg(
    [
      attribute("viewBox", "0 0 24 24"),
      attribute("fill", "none"),
      attribute("aria-hidden", "true"),
    ],
    [
      svg.path([
        attribute("d", path),
        attribute("stroke", "currentColor"),
        attribute("stroke-width", "2"),
        attribute("stroke-linecap", "round"),
        attribute("stroke-linejoin", "round"),
      ]),
    ],
  )
}
