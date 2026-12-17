//// Deprecated: use `ui_system/tween`, which has lustre_ui's API
//// (`tween(at, from, to, using)`). This module keeps the older names
//// working: `tween(function, t)` here is `tween.ease(function, t)` there.
////
//// The `Function` and `Kind` types are aliases, so values flow freely
//// between the two modules, but their constructors (`Cubic`, `Out`, ...)
//// live in `ui_system/tween`: import that module to build them.

import ui_system/tween as easing

pub type Kind =
  easing.Kind

pub type Function =
  easing.Function

/// Every function, `Linear` first, then each family as in, out, in-out.
@deprecated("Use ui_system/tween.all")
pub fn all() -> List(Function) {
  easing.all()
}

/// Ease `t`, clamped to 0.0–1.0.
@deprecated("Use ui_system/tween.ease")
pub fn tween(function: Function, t: Float) -> Float {
  easing.ease(function, t)
}

/// Interpolate between two numbers: `between(f, 10.0, 20.0, 0.5)`.
@deprecated("Use ui_system/tween.tween(t, from, to, function)")
pub fn between(function: Function, from: Float, to: Float, t: Float) -> Float {
  easing.tween(t, from, to, function)
}

/// The curve as a CSS `<easing-function>`.
@deprecated("Use ui_system/tween.to_css")
pub fn to_css(function: Function) -> String {
  easing.to_css(function)
}

/// A kebab-case name: `"linear"`, `"cubic-out"`, `"elastic-in-out"`.
@deprecated("Use ui_system/tween.to_string")
pub fn to_string(function: Function) -> String {
  easing.to_string(function)
}

/// Parse a name made by `to_string`.
@deprecated("Use ui_system/tween.from_string")
pub fn from_string(name: String) -> Result(Function, Nil) {
  easing.from_string(name)
}
