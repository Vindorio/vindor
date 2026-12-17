//// Colour roles. A role class sets the `--ui-role-*` aliases on an element
//// and everything inside it, so components pick up the role from the nearest
//// ancestor that has one. Without any, the role is `primary`.

import lustre/attribute.{type Attribute}
import ui_system/theme/palette.{type Role}

pub fn role(role: Role) -> Attribute(msg) {
  attribute.class("ui-role-" <> palette.role_name(role))
}

/// Slate greys; solid is near-black in light themes and near-white in dark.
pub fn base() -> Attribute(msg) {
  role(palette.Base)
}

/// Bluesky blue: the default.
pub fn primary() -> Attribute(msg) {
  role(palette.Primary)
}

/// Magenta: reserve it for the decision: the selected, winning or confident
/// thing.
pub fn accent() -> Attribute(msg) {
  role(palette.Accent)
}

/// lustre_ui's name for the accent role: the same magenta, the same class.
pub fn secondary() -> Attribute(msg) {
  role(palette.Accent)
}

pub fn success() -> Attribute(msg) {
  role(palette.Success)
}

pub fn warning() -> Attribute(msg) {
  role(palette.Warning)
}

pub fn danger() -> Attribute(msg) {
  role(palette.Danger)
}
