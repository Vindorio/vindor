//// A number that counts to its new value instead of jumping: `lustre-ui-ticker`.
//// When `value` changes it eases from the number on screen to the new one
//// over `duration` ms, one step per animation frame, in tabular figures so
//// the width doesn't jitter. With reduced motion it jumps straight there.
//// The first value shows without animating.
////
//// ```gleam
//// // once, at startup
//// let assert Ok(_) = ticker.register()
////
//// ticker.ticker([
////   ticker.value(model.likes),
////   ticker.duration(600),
////   ticker.easing(tween.Cubic(tween.Out)),
//// ])
//// ```
////
//// Screen readers get the final value only, not every frame.

import gleam/float
import gleam/int
import gleam/result
import lustre
import lustre/attribute.{type Attribute, attribute, class}
import lustre/component
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import ui_system/internal/motion_dom
import ui_system/tween.{type Function}

/// The custom element's tag name: `"lustre-ui-ticker"`.
pub const name = "lustre-ui-ticker"

/// The old name of `name`.
@deprecated("Use `name`")
pub const tag = name

/// Define `<lustre-ui-ticker>`. Safe to call more than once.
pub fn register() -> Result(Nil, lustre.Error) {
  case lustre.is_registered(name) {
    True -> Ok(Nil)
    False -> lustre.register(component(), name)
  }
}

// ELEMENT ---------------------------------------------------------------------

/// A `<lustre-ui-ticker>`. Give it a `value`.
pub fn ticker(attributes: List(Attribute(msg))) -> Element(msg) {
  element.element(name, [class("ui-ticker"), ..attributes], [])
}

/// The number to show. Changing it animates from the current one.
pub fn value(value: Int) -> Attribute(msg) {
  attribute("value", int.to_string(value))
}

/// How long a change takes, in milliseconds. Default 800.
pub fn duration(ms: Int) -> Attribute(msg) {
  attribute("duration", int.to_string(ms))
}

/// The easing curve for a change. Default `Cubic(Out)`. Sets the same
/// `easing-function` attribute as `easing_function`.
pub fn easing(function: Function) -> Attribute(msg) {
  easing_function(function)
}

/// The easing curve for a change, by lustre_ui's name. Default `Cubic(Out)`.
pub fn easing_function(function: Function) -> Attribute(msg) {
  attribute("easing-function", tween.to_string(function))
}

// COMPONENT -------------------------------------------------------------------

@internal
pub type Model {
  Model(
    /// The number on screen, mid-animation.
    shown: Float,
    from: Float,
    target: Int,
    duration: Int,
    easing: Function,
    /// Which animation is current; frames from older ones are dropped.
    animation: Int,
    has_value: Bool,
  )
}

@internal
pub type Msg {
  ValueChanged(Int)
  DurationChanged(Int)
  EasingChanged(Function)
  Frame(animation: Int, progress: Float)
}

@internal
pub fn component() -> lustre.App(Nil, Model, Msg) {
  lustre.component(init, update, view, [
    component.on_attribute_change("value", fn(text) {
      int.parse(text) |> result.map(ValueChanged)
    }),
    component.on_attribute_change("duration", fn(text) {
      int.parse(text) |> result.map(DurationChanged)
    }),
    component.on_attribute_change("easing-function", fn(text) {
      tween.from_string(text) |> result.map(EasingChanged)
    }),
  ])
}

@internal
pub fn init(_: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(
      shown: 0.0,
      from: 0.0,
      target: 0,
      duration: 800,
      easing: tween.Cubic(tween.Out),
      animation: 0,
      has_value: False,
    ),
    effect.none(),
  )
}

@internal
pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ValueChanged(value) if !model.has_value -> #(
      Model(
        ..model,
        shown: int.to_float(value),
        from: int.to_float(value),
        target: value,
        has_value: True,
      ),
      effect.none(),
    )
    ValueChanged(value) if value == model.target -> #(model, effect.none())
    ValueChanged(value) -> {
      let animation = model.animation + 1
      #(
        Model(..model, from: model.shown, target: value, animation:),
        animate(animation, model.duration),
      )
    }
    DurationChanged(ms) -> #(Model(..model, duration: ms), effect.none())
    EasingChanged(function) -> #(
      Model(..model, easing: function),
      effect.none(),
    )
    Frame(animation:, progress:) if animation == model.animation -> {
      let shown =
        tween.tween(
          progress,
          model.from,
          int.to_float(model.target),
          model.easing,
        )
      #(Model(..model, shown:), effect.none())
    }
    Frame(..) -> #(model, effect.none())
  }
}

fn animate(animation: Int, duration: Int) -> Effect(Msg) {
  use dispatch <- effect.from
  use progress <- motion_dom.animate(duration)
  dispatch(Frame(animation:, progress:))
}

@internal
pub fn view(model: Model) -> Element(Msg) {
  let shown = float.round(model.shown)
  html.span([class("ui-ticker-inner"), component.part("value")], [
    html.span([attribute.aria_hidden(True)], [html.text(int.to_string(shown))]),
    html.span([class("ui-visually-hidden")], [
      html.text(int.to_string(model.target)),
    ]),
  ])
}
