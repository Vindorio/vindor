//// Tabs: a tab list that switches between panels (WAI-ARIA tabs pattern),
//// with Bluesky's tab bar look: 15px semibold labels and a 2px underline
//// that slides to the selected tab. It is a custom element,
//// `<lustre-ui-tabs>`: call `register()` once in the browser before use.
////
//// Two ways to build one. lustre_ui's (from its headless rewrite), with any
//// content in the triggers:
////
//// ```gleam
//// tabs.view(
////   attributes: [tabs.value(model.feed), tabs.on_value_change(UserPickedFeed)],
////   list: tabs.list([], [
////     tabs.trigger(name: "following", attributes: [], children: [html.text("Following")]),
////     tabs.trigger(name: "discover", attributes: [], children: [html.text("Discover")]),
////   ]),
////   content: tabs.content([], [
////     tabs.panel(name: "following", attributes: [], children: following()),
////     tabs.panel(name: "discover", attributes: [], children: discover()),
////   ]),
//// )
//// ```
////
//// Or ours, with text labels and an unread dot:
////
//// ```gleam
//// tabs.tabs([tabs.label("Feeds"), tabs.on_change(UserPickedFeed)], [
////   tabs.tab(value: "following", label: "Following", content: following()),
////   tabs.tab(value: "discover", label: "Discover", content: discover())
////     |> tabs.unread(True),
//// ])
//// ```
////
//// Keyboard: the selected tab is the one tab stop (roving tabindex). Arrow
//// keys (Left/Right, or Up/Down when `vertical()`) move between tabs and
//// wrap unless `loop(False)`; Home / End jump to the first / last. With
//// automatic activation (the default) moving selects; with `manual()` (or
//// `automatic_activation(False)`) it only moves focus and Enter or Space
//// selects. Panels are `role="tabpanel"` and focusable.
////
//// Trigger and panel content is rendered in your light DOM and slotted into
//// the element. Controlled: pass `value(model.tab)` and update it from
//// `on_value_change` (or `on_change`). Uncontrolled: `default_value`, or the
//// first tab.
////
//// Events: `tabs:change` (detail `{name}`) when the user picks a different
//// tab, `tabs/list:select` (`{name}`) whenever the user activates one, and
//// `tabs/panel:open` / `tabs/panel:close` (`{name}`) on a panel's content as
//// it is shown or hidden.
////
//// Styling parts: `list`, `tab`, `label`, `dot`, `indicator`, `panel`.

import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import lustre
import lustre/attribute.{type Attribute, attribute, class}
import lustre/component
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import ui_system/internal/disclosure_dom
import ui_system/internal/disclosure_keys

/// The custom element's tag name: `"lustre-ui-tabs"`.
pub const name = "lustre-ui-tabs"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Define `<lustre-ui-tabs>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(app(), name)
  }
}

// CONSTRUCTORS ----------------------------------------------------------------

/// One tab and its panel.
pub opaque type Tab(msg) {
  Tab(value: String, label: String, content: Element(msg), unread: Bool)
}

/// A tab. `value` identifies it in `value`, `default_value` and
/// `on_change`, so keep it unique within the tabs.
pub fn tab(
  value value: String,
  label label: String,
  content content: Element(msg),
) -> Tab(msg) {
  Tab(value:, label:, content:, unread: False)
}

/// Show a small dot after the tab's label: something new is in there.
pub fn unread(tab: Tab(msg), is_unread: Bool) -> Tab(msg) {
  Tab(..tab, unread: is_unread)
}

/// A `<lustre-ui-tabs>` holding the given tabs.
pub fn tabs(
  attributes: List(Attribute(msg)),
  tabs: List(Tab(msg)),
) -> Element(msg) {
  element.element(
    name,
    [attribute("tabs", encode_tabs(tabs)), ..attributes],
    list.map(tabs, fn(tab) {
      html.div([component.slot(slot_name(tab.value))], [tab.content])
    }),
  )
}

fn encode_tabs(tabs: List(Tab(msg))) -> String {
  list.map(tabs, fn(tab) {
    Info(value: tab.value, label: tab.label, unread: tab.unread)
  })
  |> encode_info
}

fn encode_info(info: List(Info)) -> String {
  json.array(info, fn(info) {
    json.object([
      #("value", json.string(info.value)),
      #("label", json.string(info.label)),
      #("unread", json.bool(info.unread)),
    ])
  })
  |> json.to_string
}

fn slot_name(value: String) -> String {
  "panel-" <> value
}

fn trigger_slot(value: String) -> String {
  "tab-" <> value
}

// LUSTRE_UI CONSTRUCTORS ------------------------------------------------------

/// The tab list for `view`: triggers (and indicators) in order. Its
/// attributes (`horizontal`, `vertical`, `automatic_activation`, `loop`,
/// `on_select`, ...) are applied to the `<lustre-ui-tabs>` element.
pub opaque type TabsList(msg) {
  TabsList(attributes: List(Attribute(msg)), children: List(TabsListItem(msg)))
}

/// A trigger or an indicator in a `TabsList`.
pub opaque type TabsListItem(msg) {
  Trigger(
    name: String,
    attributes: List(Attribute(msg)),
    children: List(Element(msg)),
  )
  Indicator(attributes: List(Attribute(msg)), children: List(Element(msg)))
}

/// The panels for `view`. Its attributes are applied to the
/// `<lustre-ui-tabs>` element.
pub opaque type TabsContent(msg) {
  TabsContent(attributes: List(Attribute(msg)), children: List(TabsPanel(msg)))
}

/// One panel in a `TabsContent`.
pub opaque type TabsPanel(msg) {
  Panel(
    name: String,
    attributes: List(Attribute(msg)),
    children: List(Element(msg)),
  )
}

/// A `<lustre-ui-tabs>` from a tab list and its panels, lustre_ui's way.
/// Triggers with an empty or repeated name are skipped, as are panels
/// without a trigger of the same name.
pub fn view(
  attributes attributes: List(Attribute(msg)),
  list tabs_list: TabsList(msg),
  content tabs_content: TabsContent(msg),
) -> Element(msg) {
  let triggers =
    list.fold(tabs_list.children, [], fn(acc, item) {
      case item {
        Trigger(name:, attributes:, children:) ->
          case
            name == ""
            || list.any(acc, fn(seen: #(String, _, _)) { seen.0 == name })
          {
            True -> acc
            False -> [#(name, attributes, children), ..acc]
          }
        Indicator(..) -> acc
      }
    })
    |> list.reverse
  let names = list.map(triggers, fn(trigger) { trigger.0 })
  let panels =
    list.filter(tabs_content.children, fn(panel) {
      list.contains(names, panel.name)
    })
  let info =
    list.map(names, fn(name) { Info(value: name, label: "", unread: False) })

  element.element(
    name,
    list.flatten([
      [attribute("tabs", encode_info(info))],
      attributes,
      tabs_list.attributes,
      tabs_content.attributes,
    ]),
    list.append(
      list.map(triggers, fn(trigger) {
        html.span(
          [component.slot(trigger_slot(trigger.0)), ..trigger.1],
          trigger.2,
        )
      }),
      list.map(panels, fn(panel) {
        html.div(
          [component.slot(slot_name(panel.name)), ..panel.attributes],
          panel.children,
        )
      }),
    ),
  )
}

/// The tab list: `trigger`s, and optionally an `indicator`.
pub fn list(
  attributes: List(Attribute(msg)),
  children: List(TabsListItem(msg)),
) -> TabsList(msg) {
  TabsList(attributes:, children:)
}

/// A tab. `name` ties it to the `panel` of the same name and is the value
/// `value`, `default_value` and the events use.
pub fn trigger(
  name name: String,
  attributes attributes: List(Attribute(msg)),
  children children: List(Element(msg)),
) -> TabsListItem(msg) {
  Trigger(name:, attributes:, children:)
}

/// lustre_ui's selection indicator. The tabs always draw their own sliding
/// indicator, so this is accepted for compatibility and not rendered.
pub fn indicator(
  attributes: List(Attribute(msg)),
  children: List(Element(msg)),
) -> TabsListItem(msg) {
  Indicator(attributes:, children:)
}

/// The panels.
pub fn content(
  attributes: List(Attribute(msg)),
  children: List(TabsPanel(msg)),
) -> TabsContent(msg) {
  TabsContent(attributes:, children:)
}

/// A panel, shown while the trigger with the same `name` is selected. Its
/// attributes go on the element wrapping `children`.
pub fn panel(
  name name: String,
  attributes attributes: List(Attribute(msg)),
  children children: List(Element(msg)),
) -> TabsPanel(msg) {
  Panel(name:, attributes:, children:)
}

// ATTRIBUTES ------------------------------------------------------------------

/// Tabs in a row, switched with ArrowLeft / ArrowRight. The default.
pub fn horizontal() -> Attribute(msg) {
  attribute("orientation", "horizontal")
}

/// Tabs in a column beside the panel, switched with ArrowUp / ArrowDown.
pub fn vertical() -> Attribute(msg) {
  attribute("orientation", "vertical")
}

/// Arrow keys select the tab they move to. The default; right when panels
/// are cheap to show.
pub fn automatic() -> Attribute(msg) {
  attribute("activation", "automatic")
}

/// Arrow keys only move focus; Enter or Space selects. Use it when showing
/// a panel is slow (it loads data, say).
pub fn manual() -> Attribute(msg) {
  attribute("activation", "manual")
}

/// lustre_ui's switch between automatic (`True`, the default) and manual
/// (`False`) activation.
pub fn automatic_activation(enabled: Bool) -> Attribute(msg) {
  case enabled {
    True -> automatic()
    False -> manual()
  }
}

/// Whether the arrow keys wrap from the last tab to the first and back. On
/// by default.
pub fn loop(enabled: Bool) -> Attribute(msg) {
  attribute("loop", case enabled {
    True -> "true"
    False -> "false"
  })
}

/// A segmented look: tabs in a rounded track, the selected one on a raised
/// thumb that slides between them.
pub fn pills() -> Attribute(msg) {
  class("ui-tabs-pills")
}

/// Stretch the tabs to share the full width, like Bluesky's profile tabs.
pub fn full_width() -> Attribute(msg) {
  class("ui-tabs-full")
}

/// The tab list's accessible name (`aria-label`). Give one unless a visible
/// heading already names the tabs.
pub fn label(text: String) -> Attribute(msg) {
  attribute("label", text)
}

/// Control the selected tab from your model. Pair it with `on_change`.
pub fn value(selected: String) -> Attribute(msg) {
  attribute("value", selected)
}

/// The tab selected at first when uncontrolled; the first tab if not given.
pub fn default_value(selected: String) -> Attribute(msg) {
  attribute("default-value", selected)
}

/// Fires with the tab's name when the user selects a different tab (the
/// `tabs:change` event, detail `{name}`).
pub fn on_value_change(handler: fn(String) -> msg) -> Attribute(msg) {
  event.on(
    change_event,
    disclosure_dom.own_detail(decode.at(["name"], decode.string))
      |> decode.map(handler),
  )
}

/// Another name for `on_value_change`.
pub fn on_change(handler: fn(String) -> msg) -> Attribute(msg) {
  on_value_change(handler)
}

/// Fires with the tab's name whenever the user activates a tab (click,
/// Enter, Space, or an arrow key with automatic activation), even the
/// selected one. Detail `{name}`.
pub fn on_select(handler: fn(String) -> msg) -> Attribute(msg) {
  event.on(
    select_event,
    decode.at(["detail", "name"], decode.string) |> decode.map(handler),
  )
}

/// Fires with the panel's name when a panel is shown. The event is
/// dispatched on the panel's content wrapper and bubbles, so put this on a
/// `panel` or on the whole tabs.
pub fn on_open(handler: fn(String) -> msg) -> Attribute(msg) {
  event.on(
    open_event,
    decode.at(["detail", "name"], decode.string) |> decode.map(handler),
  )
}

/// Fires with the panel's name when a panel is hidden. Like `on_open`.
pub fn on_close(handler: fn(String) -> msg) -> Attribute(msg) {
  event.on(
    close_event,
    decode.at(["detail", "name"], decode.string) |> decode.map(handler),
  )
}

const change_event = "tabs:change"

const select_event = "tabs/list:select"

const open_event = "tabs/panel:open"

const close_event = "tabs/panel:close"

// COMPONENT -------------------------------------------------------------------

@internal
pub type Info {
  Info(value: String, label: String, unread: Bool)
}

@internal
pub type Model {
  Model(
    tabs: List(Info),
    selected: String,
    controlled: Bool,
    vertical: Bool,
    manual: Bool,
    loop: Bool,
    label: String,
  )
}

@internal
pub type Msg {
  ParentSetTabs(List(Info))
  /// `Some` controls the selected tab; `None` (attribute removed) hands it
  /// back to the element.
  ParentSetValue(Option(String))
  ParentSetDefault(String)
  ParentSetVertical(Bool)
  ParentSetManual(Bool)
  ParentSetLoop(Bool)
  ParentSetLabel(String)
  UserSelected(String)
  UserNavigated(from: Int, move: disclosure_keys.Move)
  Connected
}

@internal
pub fn app() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, render, [
    component.on_attribute_change("tabs", fn(value) {
      json.parse(value, decode.list(info_decoder()))
      |> result.replace_error(Nil)
      |> result.map(ParentSetTabs)
    }),
    component.on_attribute_change("value", fn(value) {
      Ok(
        ParentSetValue(case value {
          "" -> None
          _ -> Some(value)
        }),
      )
    }),
    // A removed `default-value` arrives as "" and is ignored.
    component.on_attribute_change("default-value", fn(value) {
      case value {
        "" -> Error(Nil)
        _ -> Ok(ParentSetDefault(value))
      }
    }),
    component.on_attribute_change("orientation", fn(value) {
      Ok(ParentSetVertical(value == "vertical"))
    }),
    component.on_attribute_change("activation", fn(value) {
      Ok(ParentSetManual(value == "manual"))
    }),
    component.on_attribute_change("loop", fn(value) {
      Ok(ParentSetLoop(value != "false"))
    }),
    component.on_attribute_change("label", fn(value) {
      Ok(ParentSetLabel(value))
    }),
    component.on_connect(Connected),
  ])
}

fn info_decoder() -> decode.Decoder(Info) {
  use value <- decode.field("value", decode.string)
  use label <- decode.field("label", decode.string)
  use unread <- decode.optional_field("unread", False, decode.bool)
  decode.success(Info(value:, label:, unread:))
}

@internal
pub fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(
      tabs: [],
      selected: "",
      controlled: False,
      vertical: False,
      manual: False,
      loop: True,
      label: "",
    ),
    effect.none(),
  )
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  let #(next, effect) = step(model, msg)
  let before = active(model)
  let after = active(next)
  case before == after {
    True -> #(next, effect)
    False -> #(
      next,
      effect.batch([
        effect,
        case before {
          "" -> effect.none()
          _ ->
            disclosure_dom.dispatch_on_slotted(
              slot_name(before),
              close_event,
              before,
            )
        },
        case after {
          "" -> effect.none()
          _ ->
            disclosure_dom.dispatch_on_slotted(
              slot_name(after),
              open_event,
              after,
            )
        },
      ]),
    )
  }
}

fn step(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ParentSetTabs(tabs) -> #(Model(..model, tabs:), measure())
    ParentSetValue(Some(selected)) -> #(
      Model(..model, selected:, controlled: True),
      measure(),
    )
    ParentSetValue(None) -> #(Model(..model, controlled: False), effect.none())
    ParentSetDefault(_) if model.controlled -> #(model, effect.none())
    ParentSetDefault(selected) -> #(Model(..model, selected:), measure())
    ParentSetVertical(vertical) -> #(Model(..model, vertical:), measure())
    ParentSetManual(manual) -> #(Model(..model, manual:), effect.none())
    ParentSetLoop(loop) -> #(Model(..model, loop:), effect.none())
    ParentSetLabel(label) -> #(Model(..model, label:), effect.none())
    Connected -> #(
      model,
      effect.batch([
        disclosure_dom.sync_indicator(),
        disclosure_dom.watch_indicator(),
      ]),
    )

    UserSelected(value) -> select(model, value)

    UserNavigated(from:, move:) -> {
      let index =
        disclosure_keys.step(from, list.length(model.tabs), move, model.loop)
      let focus = disclosure_dom.focus("#" <> tab_id(index))
      case model.manual, list.drop(model.tabs, index) {
        False, [info, ..] -> {
          let #(model, effect) = select(model, info.value)
          #(model, effect.batch([effect, focus]))
        }
        _, _ -> #(model, focus)
      }
    }
  }
}

fn select(model: Model, value: String) -> #(Model, Effect(Msg)) {
  let selected =
    event.emit(select_event, json.object([#("name", json.string(value))]))
  let emit =
    effect.batch([
      selected,
      event.emit(change_event, json.object([#("name", json.string(value))])),
    ])
  case value == active(model), model.controlled {
    True, _ -> #(model, selected)
    False, True -> #(model, emit)
    False, False -> #(
      Model(..model, selected: value),
      effect.batch([emit, measure()]),
    )
  }
}

fn measure() -> Effect(Msg) {
  disclosure_dom.sync_indicator()
}

/// The selected tab's value: the chosen one if it exists, else the first.
@internal
pub fn active(model: Model) -> String {
  case list.any(model.tabs, fn(info) { info.value == model.selected }) {
    True -> model.selected
    False ->
      case model.tabs {
        [first, ..] -> first.value
        [] -> ""
      }
  }
}

fn tab_id(index: Int) -> String {
  "tab-" <> int.to_string(index)
}

fn panel_id(index: Int) -> String {
  "panel-" <> int.to_string(index)
}

@internal
pub fn render(model: Model) -> Element(Msg) {
  let selected = active(model)
  let orientation = case model.vertical {
    True -> "vertical"
    False -> "horizontal"
  }
  let keys = case model.vertical {
    True -> disclosure_keys.Vertical
    False -> disclosure_keys.Horizontal
  }

  html.div([class("ui-tabs-root"), attribute.data("orientation", orientation)], [
    html.div(
      [
        class("ui-tabs-list"),
        component.part("list"),
        attribute.role("tablist"),
        case model.vertical {
          True -> attribute.aria_orientation("vertical")
          False -> attribute.none()
        },
        case model.label {
          "" -> attribute.none()
          label -> attribute.aria_label(label)
        },
      ],
      list.flatten([
        list.index_map(model.tabs, fn(info, index) {
          view_tab(info, index, info.value == selected, keys)
        }),
        [
          html.span(
            [
              class("ui-tabs-indicator"),
              component.part("indicator"),
              attribute.aria_hidden(True),
            ],
            [],
          ),
        ],
      ]),
    ),
    html.div(
      [class("ui-tabs-panels")],
      list.index_map(model.tabs, fn(info, index) {
        html.div(
          [
            class("ui-tabs-panel"),
            component.part("panel"),
            attribute.role("tabpanel"),
            attribute.id(panel_id(index)),
            attribute.aria_labelledby(tab_id(index)),
            attribute.tabindex(0),
            attribute.hidden(info.value != selected),
          ],
          [component.named_slot(slot_name(info.value), [], [])],
        )
      }),
    ),
  ])
}

fn view_tab(
  info: Info,
  index: Int,
  is_selected: Bool,
  keys: disclosure_keys.Orientation,
) -> Element(Msg) {
  html.button(
    [
      class("ui-tabs-tab"),
      component.part("tab"),
      attribute.type_("button"),
      attribute.role("tab"),
      attribute.id(tab_id(index)),
      attribute.aria_selected(is_selected),
      attribute.aria_controls(panel_id(index)),
      attribute.tabindex(case is_selected {
        True -> 0
        False -> -1
      }),
      event.on_click(UserSelected(info.value)),
      disclosure_keys.on_navigate(keys, fn(move) {
        UserNavigated(from: index, move:)
      }),
    ],
    [
      html.span([class("ui-tabs-label"), component.part("label")], [
        component.named_slot(trigger_slot(info.value), [], [
          html.text(info.label),
        ]),
      ]),
      case info.unread {
        True ->
          html.span(
            [
              class("ui-tabs-dot"),
              component.part("dot"),
              attribute.role("img"),
              attribute.aria_label("unread"),
            ],
            [],
          )
        False -> element.none()
      },
    ],
  )
}
