//// Menu: a button that opens a list of actions (the WAI-ARIA menu button
//// pattern). The look is Bluesky's: a compact bordered panel, semibold ink
//// labels, a soft hover, destructive actions in danger ink, hairline
//// separators.
////
//// ```gleam
//// menu.menu(
////   [menu.on_select(UserPickedPostAction)],
////   trigger: button.button([button.ghost(), button.icon(), attribute.aria_label("More")], [icon]),
////   items: [
////     menu.item(value: "copy", label: "Copy link"),
////     menu.item_of([], value: "mute", children: [
////       html.text("Mute thread"),
////       menu.shortcut("M"),
////     ]),
////     menu.separator(),
////     menu.destructive_item(value: "delete", label: "Delete post"),
////   ],
//// )
//// ```
////
//// Keyboard: Enter, Space or ArrowDown on the trigger opens the menu on its
//// first item, ArrowUp on its last; in the menu, ArrowUp/ArrowDown move
//// (wrapping), Home/End jump, typing a label's first letters jumps to it,
//// Enter/Space pick, Escape closes and returns focus to the trigger, Tab
//// closes. A click outside closes it too.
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
import lustre/event
import ui_system/internal/overlay_dom
import ui_system/internal/overlay_position
import ui_system/placement.{type Placement}

/// The custom element's tag name: `"lustre-ui-menu"`.
pub const name = "lustre-ui-menu"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Register `<lustre-ui-menu>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

/// A trigger button and the menu it opens. The trigger gets
/// `aria-haspopup="menu"`, `aria-expanded` and `aria-controls`.
pub fn menu(
  attributes: List(Attribute(msg)),
  trigger trigger: Element(msg),
  items items: List(Element(msg)),
) -> Element(msg) {
  element.element(name, [class("ui-menu"), ..attributes], [
    html.span([component.slot("trigger"), class("ui-menu-trigger")], [trigger]),
    html.div(
      [component.slot("menu"), class("ui-menu-list"), attribute.role("menu")],
      items,
    ),
  ])
}

// ITEMS -----------------------------------------------------------------------

/// An action with a text label. `value` is what `on_select` reports.
pub fn item(value value: String, label label: String) -> Element(msg) {
  item_of([], value:, children: [html.text(label)])
}

/// An action with any content: an `icon`, the label text, a `shortcut`.
/// Add `destructive()` or `disabled(True)` to the attributes.
pub fn item_of(
  attributes: List(Attribute(msg)),
  value value: String,
  children children: List(Element(msg)),
) -> Element(msg) {
  html.div(
    [
      class("ui-menu-item"),
      attribute.role("menuitem"),
      attribute.tabindex(-1),
      attribute("data-value", value),
      ..attributes
    ],
    children,
  )
}

/// An action that destroys something, in the danger colour.
pub fn destructive_item(
  value value: String,
  label label: String,
) -> Element(msg) {
  item_of([destructive()], value:, children: [html.text(label)])
}

/// Mark an `item_of` as destructive: danger ink, through the danger role.
pub fn destructive() -> Attribute(msg) {
  class("ui-menu-item-destructive ui-role-danger")
}

/// Make an item unavailable: it stays visible but is skipped by the
/// keyboard and cannot be picked.
pub fn disabled(is_disabled: Bool) -> Attribute(msg) {
  case is_disabled {
    True -> attribute.aria_disabled(True)
    False -> attribute.none()
  }
}

/// An icon at the start (or end) of an item.
pub fn icon(icon: Element(msg)) -> Element(msg) {
  html.span([class("ui-menu-icon"), attribute.aria_hidden(True)], [icon])
}

/// Keyboard shortcut text at the end of an item: `"⌘C"`.
pub fn shortcut(text: String) -> Element(msg) {
  html.span([class("ui-menu-shortcut"), attribute.aria_hidden(True)], [
    html.text(text),
  ])
}

/// A 1px line between groups of items.
pub fn separator() -> Element(msg) {
  html.div([class("ui-menu-separator"), attribute.role("separator")], [])
}

/// A small uppercase heading over the items that follow. To also name the
/// group for screen readers, use `group`.
pub fn group_label(text: String) -> Element(msg) {
  html.div([class("ui-menu-group-label"), attribute.role("presentation")], [
    html.text(text),
  ])
}

/// Items under a heading, named as a group for assistive technology.
pub fn group(
  label label: String,
  items items: List(Element(msg)),
) -> Element(msg) {
  html.div(
    [
      class("ui-menu-group"),
      attribute.role("group"),
      attribute.aria_label(label),
    ],
    [
      html.div([class("ui-menu-group-label"), attribute.aria_hidden(True)], [
        html.text(label),
      ]),
      ..items
    ],
  )
}

// ATTRIBUTES ------------------------------------------------------------------

/// Control whether the menu is open. It then only opens or closes when you
/// change this: handle `on_open_change` and pass the value back.
pub fn open(is_open: Bool) -> Attribute(msg) {
  attribute("open", overlay_dom.bool_string(is_open))
}

/// Where the menu goes relative to the trigger. Default `BottomStart`.
pub fn placement(placement: Placement) -> Attribute(msg) {
  attribute("placement", placement.to_string(placement))
}

/// Distance from the trigger in px. Default 4.
pub fn gap(px: Int) -> Attribute(msg) {
  attribute("gap", int.to_string(px))
}

/// The user picked an item: its `value`.
pub fn on_select(handler: fn(String) -> msg) -> Attribute(msg) {
  event.on(
    "select",
    overlay_dom.own_detail(decode.string) |> decode.map(handler),
  )
}

/// The user asked to open (`True`) or close (`False`) the menu.
pub fn on_open_change(handler: fn(Bool) -> msg) -> Attribute(msg) {
  event.on(
    "open-change",
    overlay_dom.own_detail(decode.bool) |> decode.map(handler),
  )
}

// COMPONENT -------------------------------------------------------------------

/// The gap when `gap` is not set, in px.
pub const default_gap = 4

@internal
pub type Item {
  Item(value: String, label: String, disabled: Bool)
}

/// Which item gets focus when the menu opens.
@internal
pub type Landing {
  NoLanding
  FirstItem
  LastItem
}

@internal
pub type Model {
  Model(
    open: Bool,
    controlled: Bool,
    placement: Placement,
    gap: Int,
    items: List(Item),
    /// Index of the focused item, or -1.
    active: Int,
    /// Where focus goes once a requested open happens.
    landing: Landing,
    typeahead: String,
    timer: Int,
  )
}

@internal
pub type Msg {
  ParentSetOpen(Bool)
  ParentSetPlacement(Placement)
  ParentSetGap(Int)
  ItemsChanged(List(Item))
  TriggerClicked
  TriggerPressedKey(Landing)
  MenuPressedDown
  MenuPressedUp
  MenuPressedHome
  MenuPressedEnd
  MenuPressedEnter
  MenuPressedEscape
  MenuPressedTab
  MenuTyped(String)
  ItemClicked(String)
  ItemHovered(String)
  UserDismissed(overlay_dom.Dismissal)
  TypeaheadExpired(Int)
  SlotChanged
  Connected
  Disconnected
}

const item_selector = ":scope > [slot=\"menu\"] [role^=\"menuitem\"]"

/// The Lustre app behind `<lustre-ui-menu>`, for tests.
@internal
pub fn app() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("open", fn(value) {
      Ok(ParentSetOpen(value == "true"))
    }),
    component.on_attribute_change("placement", fn(value) {
      Ok(ParentSetPlacement(placement.parse(value, placement.BottomStart)))
    }),
    component.on_attribute_change("gap", fn(value) {
      Ok(ParentSetGap(int.parse(value) |> result.unwrap(default_gap)))
    }),
    component.on_connect(Connected),
    component.on_disconnect(Disconnected),
  ])
}

fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(
      open: False,
      controlled: False,
      placement: placement.BottomStart,
      gap: default_gap,
      items: [],
      active: -1,
      landing: NoLanding,
      typeahead: "",
      timer: 0,
    ),
    effect.none(),
  )
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ParentSetOpen(open) -> set_open(Model(..model, controlled: True), open)
    ParentSetPlacement(placement) -> resync(Model(..model, placement:))
    ParentSetGap(gap) -> resync(Model(..model, gap:))
    ItemsChanged(items) -> #(Model(..model, items:), effect.none())

    TriggerClicked ->
      case model.open {
        True -> request(model, False, NoLanding)
        False -> request(model, True, FirstItem)
      }
    TriggerPressedKey(landing) ->
      case model.open {
        True -> focus(model, land(model, landing))
        False -> request(model, True, landing)
      }

    MenuPressedDown -> focus(model, step(model, model.active, 1))
    MenuPressedUp -> focus(model, step(model, model.active, -1))
    MenuPressedHome -> focus(model, land(model, FirstItem))
    MenuPressedEnd -> focus(model, land(model, LastItem))
    MenuPressedEnter ->
      case nth(model.items, model.active) {
        Ok(item) -> choose(model, item)
        Error(Nil) -> #(model, effect.none())
      }
    MenuPressedEscape -> {
      let #(model, effects) = request(model, False, NoLanding)
      #(model, effect.batch([effects, focus_trigger()]))
    }
    MenuPressedTab -> request(model, False, NoLanding)
    MenuTyped(char) -> typeahead(model, char)

    ItemClicked(value) ->
      case find(model.items, value) {
        Ok(#(item, _)) -> choose(model, item)
        Error(Nil) -> #(model, effect.none())
      }
    ItemHovered(value) ->
      case find(model.items, value) {
        Ok(#(item, index)) if !item.disabled && index != model.active ->
          focus(model, index)
        _ -> #(model, effect.none())
      }

    UserDismissed(overlay_dom.Escape) -> {
      let #(model, effects) = request(model, False, NoLanding)
      #(model, effect.batch([effects, focus_trigger()]))
    }
    UserDismissed(overlay_dom.Outside) -> request(model, False, NoLanding)

    TypeaheadExpired(timer) if timer == model.timer -> #(
      Model(..model, typeahead: ""),
      effect.none(),
    )
    TypeaheadExpired(_) -> #(model, effect.none())

    SlotChanged -> #(model, sync(model))
    Connected -> #(model, effect.batch([watch_items(), sync(model)]))
    Disconnected -> #(model, teardown())
  }
}

fn resync(model: Model) -> #(Model, Effect(Msg)) {
  #(model, sync(model))
}

/// Ask to open or close. Uncontrolled menus do it at once; controlled ones
/// remember where focus should land when the parent opens them.
fn request(
  model: Model,
  open: Bool,
  landing: Landing,
) -> #(Model, Effect(Msg)) {
  case open == model.open {
    True -> #(model, effect.none())
    False -> {
      let emit = event.emit("open-change", json.bool(open))
      let model = Model(..model, landing:)
      case model.controlled {
        True -> #(model, emit)
        False -> {
          let #(model, effects) = set_open(model, open)
          #(model, effect.batch([emit, effects]))
        }
      }
    }
  }
}

fn set_open(model: Model, open: Bool) -> #(Model, Effect(Msg)) {
  case open, model.open {
    True, False -> {
      let active = land(model, model.landing)
      let model =
        Model(..model, open: True, active:, landing: NoLanding, typeahead: "")
      #(model, effect.batch([sync(model), focus_item(active)]))
    }
    False, True -> {
      let model = Model(..model, open: False, active: -1, landing: NoLanding)
      #(model, sync(model))
    }
    _, _ -> #(model, sync(model))
  }
}

fn choose(model: Model, item: Item) -> #(Model, Effect(Msg)) {
  case item.disabled {
    True -> #(model, effect.none())
    False -> {
      let #(model, effects) = request(model, False, NoLanding)
      #(
        model,
        effect.batch([
          event.emit("select", json.string(item.value)),
          effects,
          focus_trigger(),
        ]),
      )
    }
  }
}

fn focus(model: Model, index: Int) -> #(Model, Effect(Msg)) {
  case index < 0 {
    True -> #(model, effect.none())
    False -> #(Model(..model, active: index), focus_item(index))
  }
}

/// The first or last enabled item, or -1.
fn land(model: Model, landing: Landing) -> Int {
  case landing {
    NoLanding -> -1
    FirstItem -> step(model, -1, 1)
    LastItem -> step(model, list.length(model.items), -1)
  }
}

/// The next enabled item from `from` in `direction`, wrapping around.
@internal
pub fn step(model: Model, from: Int, direction: Int) -> Int {
  let count = list.length(model.items)
  let enabled =
    list.index_map(model.items, fn(item, index) { #(item, index) })
    |> list.filter(fn(pair) { !{ pair.0 }.disabled })
    |> list.map(fn(pair) { pair.1 })
  case enabled {
    [] -> -1
    _ -> {
      let distance = fn(index) {
        { { index - from } * direction + count * 2 - 1 } % count
      }
      list.fold(enabled, #(-1, count + 1), fn(best, index) {
        let d = distance(index)
        case d < best.1 {
          True -> #(index, d)
          False -> best
        }
      }).0
    }
  }
}

/// Jump to the next item whose label starts with what was typed in the last
/// half second.
fn typeahead(model: Model, char: String) -> #(Model, Effect(Msg)) {
  let buffer = model.typeahead <> string.lowercase(char)
  // A repeated single letter cycles; a longer prefix refines in place.
  let start = case string.length(buffer) {
    1 -> model.active + 1
    _ -> int.max(model.active, 0)
  }
  let count = list.length(model.items)
  let ordered =
    list.index_map(model.items, fn(item, index) { #(item, index) })
    |> list.sort(fn(a, b) {
      int.compare(
        { a.1 - start + count } % count,
        { b.1 - start + count } % count,
      )
    })
  let match =
    list.find(ordered, fn(pair) {
      !{ pair.0 }.disabled
      && string.starts_with(string.lowercase({ pair.0 }.label), buffer)
    })
  let timer = model.timer + 1
  let model = Model(..model, typeahead: buffer, timer:)
  let expire =
    effect.from(fn(dispatch) {
      overlay_dom.after(500, fn() { dispatch(TypeaheadExpired(timer)) })
    })
  case match {
    Ok(#(_, index)) -> {
      let #(model, effects) = focus(model, index)
      #(model, effect.batch([effects, expire]))
    }
    Error(Nil) -> #(model, expire)
  }
}

fn nth(items: List(a), index: Int) -> Result(a, Nil) {
  case index < 0 {
    True -> Error(Nil)
    False -> list.drop(items, index) |> list.first
  }
}

fn find(items: List(Item), value: String) -> Result(#(Item, Int), Nil) {
  list.index_map(items, fn(item, index) { #(item, index) })
  |> list.find(fn(pair) { { pair.0 }.value == value })
}

// EFFECTS ---------------------------------------------------------------------

fn sync(model: Model) -> Effect(Msg) {
  use dispatch, root <- effect.before_paint
  let trigger = overlay_dom.trigger(root)
  let list = overlay_dom.slotted(root, "menu")
  let list_id = result.map(list, overlay_dom.ensure_id(_, "ui-menu"))
  case trigger {
    Ok(node) -> {
      let trigger_id = overlay_dom.ensure_id(node, "ui-menu-trigger")
      overlay_dom.set_attributes(node, [
        #("aria-haspopup", Ok("menu")),
        #("aria-expanded", Ok(overlay_dom.bool_string(model.open))),
        #("aria-controls", list_id),
      ])
      case list {
        Ok(menu) ->
          overlay_dom.set_attributes(menu, [
            #("aria-labelledby", Ok(trigger_id)),
          ])
        Error(Nil) -> Nil
      }
    }
    Error(Nil) -> Nil
  }
  case overlay_dom.inner(root, ".ui-menu-panel"), trigger, model.open {
    Ok(panel), Ok(anchor), True -> {
      overlay_position.start(
        anchor,
        panel,
        overlay_position.Options(
          placement: model.placement,
          gap: model.gap,
          equal_width: False,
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

/// Focus an item after the render that opens the menu, so it is visible.
fn focus_item(index: Int) -> Effect(Msg) {
  use _, root <- effect.after_paint
  case index < 0 {
    True -> Nil
    False ->
      case nth(overlay_dom.light_all(root, item_selector), index) {
        Ok(node) -> overlay_dom.focus(node)
        Error(Nil) -> Nil
      }
  }
}

fn focus_trigger() -> Effect(Msg) {
  use _, root <- effect.after_paint
  case overlay_dom.trigger(root) {
    Ok(node) -> overlay_dom.focus(node)
    Error(Nil) -> Nil
  }
}

fn watch_items() -> Effect(Msg) {
  use dispatch, root <- effect.before_paint
  overlay_dom.observe(root, fn() {
    overlay_dom.light_all(root, item_selector)
    |> list.map(fn(node) {
      Item(
        value: overlay_dom.attribute(node, "data-value"),
        label: overlay_dom.text(node),
        disabled: overlay_dom.attribute(node, "aria-disabled") == "true",
      )
    })
    |> ItemsChanged
    |> dispatch
  })
}

fn teardown() -> Effect(Msg) {
  use _, root <- effect.before_paint
  overlay_dom.remove_layer(root)
  overlay_dom.unobserve(root)
  case overlay_dom.inner(root, ".ui-menu-panel") {
    Ok(panel) -> overlay_position.stop(panel)
    Error(Nil) -> Nil
  }
}

// VIEW ------------------------------------------------------------------------

fn view(model: Model) -> Element(Msg) {
  element.fragment([
    component.named_slot(
      "trigger",
      [
        event.on_click(TriggerClicked),
        on_trigger_keydown(),
        event.on("slotchange", decode.success(SlotChanged)),
      ],
      [],
    ),
    html.div(
      [
        class("ui-overlay ui-menu-panel"),
        component.part("panel"),
        attribute.popover("manual"),
        attribute("data-state", case model.open {
          True -> "open"
          False -> "closed"
        }),
      ],
      [
        component.named_slot(
          "menu",
          [
            on_menu_keydown(),
            event.on("click", item_value() |> decode.map(ItemClicked)),
            event.on("mouseover", item_value() |> decode.map(ItemHovered)),
            event.on("slotchange", decode.success(SlotChanged)),
          ],
          [],
        ),
      ],
    ),
  ])
}

/// The `data-value` of the item an event happened on. Item children have
/// `pointer-events: none`, so the target is the item itself.
fn item_value() -> decode.Decoder(String) {
  decode.at(["target", "dataset", "value"], decode.string)
}

fn handled(msg: Msg) -> decode.Decoder(event.Handler(Msg)) {
  decode.success(event.handler(
    msg,
    prevent_default: True,
    stop_propagation: False,
  ))
}

fn ignored() -> decode.Decoder(event.Handler(Msg)) {
  decode.failure(
    event.handler(SlotChanged, prevent_default: False, stop_propagation: False),
    "unhandled key",
  )
}

fn on_trigger_keydown() -> Attribute(Msg) {
  event.advanced("keydown", {
    use key <- decode.field("key", decode.string)
    case key {
      "ArrowDown" | "Enter" | " " -> handled(TriggerPressedKey(FirstItem))
      "ArrowUp" -> handled(TriggerPressedKey(LastItem))
      _ -> ignored()
    }
  })
}

fn on_menu_keydown() -> Attribute(Msg) {
  event.advanced("keydown", {
    use key <- decode.field("key", decode.string)
    use ctrl <- decode.optional_field("ctrlKey", False, decode.bool)
    use meta <- decode.optional_field("metaKey", False, decode.bool)
    use alt <- decode.optional_field("altKey", False, decode.bool)
    case key {
      "ArrowDown" -> handled(MenuPressedDown)
      "ArrowUp" -> handled(MenuPressedUp)
      "Home" | "PageUp" -> handled(MenuPressedHome)
      "End" | "PageDown" -> handled(MenuPressedEnd)
      "Enter" | " " -> handled(MenuPressedEnter)
      "Escape" -> handled(MenuPressedEscape)
      "Tab" ->
        decode.success(event.handler(
          MenuPressedTab,
          prevent_default: False,
          stop_propagation: False,
        ))
      _ ->
        case string.length(key) == 1 && !ctrl && !meta && !alt {
          True -> handled(MenuTyped(key))
          False -> ignored()
        }
    }
  })
}
