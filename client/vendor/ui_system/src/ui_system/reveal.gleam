//// Text that fades and rises into place, word by word or letter by letter,
//// when it scrolls into view: `lustre-ui-reveal`. Each piece starts `stagger` ms
//// after the one before and takes `duration` ms. With reduced motion the
//// text is simply there.
////
//// ```gleam
//// // once, at startup
//// let assert Ok(_) = reveal.register()
////
//// html.h1([], [
////   reveal.reveal([
////     reveal.value("Hello there"),
////     reveal.by_character(),
////     reveal.stagger(20),
////   ]),
//// ])
//// ```
////
//// By default the text hides again when it leaves the viewport, so it plays
//// each time it comes back; `once()` keeps it shown after the first time.
//// Screen readers get the whole text in one piece.

import gleam/int
import gleam/list
import gleam/result
import gleam/string
import lustre
import lustre/attribute.{type Attribute, attribute, class}
import lustre/component
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/internal/motion_dom
import ui_system/tween.{type Function}

/// The custom element's tag name: `"lustre-ui-reveal"`.
pub const name = "lustre-ui-reveal"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Define `<lustre-ui-reveal>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(component(), name)
  }
}

// ELEMENT ---------------------------------------------------------------------

/// A `<lustre-ui-reveal>`. Give it the text to show with `value`.
pub fn reveal(attributes: List(Attribute(msg))) -> Element(msg) {
  element.element(name, [class("ui-reveal-host"), ..attributes], [])
}

/// The text to reveal.
pub fn value(message: String) -> Attribute(msg) {
  attribute("value", message)
}

/// Reveal one word at a time (the default).
pub fn by_word() -> Attribute(msg) {
  attribute("by", "word")
}

/// Reveal one character at a time.
pub fn by_character() -> Attribute(msg) {
  attribute("by", "character")
}

/// How long each piece takes, in milliseconds. Default 500.
pub fn duration(ms: Int) -> Attribute(msg) {
  attribute("duration", int.to_string(ms))
}

/// The easing curve for each piece. Default `Cubic(Out)`. Sets the same
/// `easing-function` attribute as `easing_function`.
pub fn easing(function: Function) -> Attribute(msg) {
  easing_function(function)
}

/// The easing curve for each piece, by lustre_ui's name. Default
/// `Cubic(Out)`.
pub fn easing_function(function: Function) -> Attribute(msg) {
  attribute("easing-function", tween.to_string(function))
}

/// The delay between one piece and the next, in milliseconds. Default 60.
pub fn stagger(ms: Int) -> Attribute(msg) {
  attribute("stagger", int.to_string(ms))
}

/// Play the first time the text comes into view, then stay shown.
pub fn once() -> Attribute(msg) {
  attribute("once", "true")
}

// COMPONENT -------------------------------------------------------------------

@internal
pub type Split {
  Words
  Characters
}

@internal
pub type Model {
  Model(
    text: String,
    split: Split,
    duration: Int,
    easing: Function,
    stagger: Int,
    once: Bool,
    visible: Bool,
  )
}

@internal
pub type Msg {
  TextChanged(String)
  SplitChanged(Split)
  DurationChanged(Int)
  EasingChanged(Function)
  StaggerChanged(Int)
  OnceChanged(Bool)
  Connected
  Disconnected
  VisibilityChanged(Bool)
}

@internal
pub fn component() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("value", fn(text) { Ok(TextChanged(text)) }),
    component.on_attribute_change("by", fn(text) {
      case text {
        "character" | "characters" | "char" -> Ok(SplitChanged(Characters))
        _ -> Ok(SplitChanged(Words))
      }
    }),
    component.on_attribute_change("duration", fn(text) {
      int.parse(text) |> result.map(DurationChanged)
    }),
    component.on_attribute_change("easing-function", fn(text) {
      tween.from_string(text) |> result.map(EasingChanged)
    }),
    component.on_attribute_change("stagger", fn(text) {
      int.parse(text) |> result.map(StaggerChanged)
    }),
    component.on_attribute_change("once", fn(text) {
      Ok(OnceChanged(text != "false"))
    }),
    component.on_connect(Connected),
    component.on_disconnect(Disconnected),
  ])
}

@internal
pub fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(
      text: "",
      split: Words,
      duration: 500,
      easing: tween.Cubic(tween.Out),
      stagger: 60,
      once: False,
      visible: False,
    ),
    effect.none(),
  )
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    TextChanged(text) -> #(Model(..model, text:), effect.none())
    SplitChanged(split) -> #(Model(..model, split:), effect.none())
    DurationChanged(duration) -> #(Model(..model, duration:), effect.none())
    EasingChanged(easing) -> #(Model(..model, easing:), effect.none())
    StaggerChanged(stagger) -> #(Model(..model, stagger:), effect.none())
    OnceChanged(once) -> #(Model(..model, once:), effect.none())
    Connected -> #(model, {
      use dispatch, root <- effect.before_paint
      use visible <- motion_dom.observe_visibility(root)
      dispatch(VisibilityChanged(visible))
    })
    Disconnected -> #(model, {
      use _, root <- effect.before_paint
      motion_dom.unobserve_visibility(root)
    })
    VisibilityChanged(True) -> #(Model(..model, visible: True), effect.none())
    VisibilityChanged(False) if model.once && model.visible -> #(
      model,
      effect.none(),
    )
    VisibilityChanged(False) -> #(Model(..model, visible: False), effect.none())
  }
}

@internal
pub fn view(model: Model) -> Element(Msg) {
  html.span(
    [
      class("ui-reveal"),
      attribute.classes([#("ui-reveal-visible", model.visible)]),
      component.part("text"),
      attribute.style("--_duration", int.to_string(model.duration) <> "ms"),
      attribute.style("--_stagger", int.to_string(model.stagger) <> "ms"),
      attribute.style("--_easing", tween.to_css(model.easing)),
    ],
    [
      html.span([class("ui-visually-hidden")], [html.text(model.text)]),
      html.span([attribute.aria_hidden(True)], pieces(model.text, model.split)),
    ],
  )
}

fn pieces(text: String, split: Split) -> List(Element(Msg)) {
  let words = string.split(text, " ") |> list.filter(fn(word) { word != "" })
  let #(_, elements) =
    list.index_fold(words, #(0, []), fn(acc, word, position) {
      let #(index, elements) = acc
      let space = case position {
        0 -> []
        _ -> [html.text(" ")]
      }
      case split {
        Words -> #(index + 1, [
          piece(word, index),
          ..list.append(space, elements)
        ])
        Characters -> {
          let #(next, letters) =
            list.fold(string.to_graphemes(word), #(index, []), fn(acc, char) {
              #(acc.0 + 1, [piece(char, acc.0), ..acc.1])
            })
          let word = html.span([class("ui-reveal-word")], list.reverse(letters))
          #(next, [word, ..list.append(space, elements)])
        }
      }
    })
  list.reverse(elements)
}

fn piece(text: String, index: Int) -> Element(Msg) {
  html.span(
    [class("ui-reveal-piece"), attribute.style("--_i", int.to_string(index))],
    [html.text(text)],
  )
}
