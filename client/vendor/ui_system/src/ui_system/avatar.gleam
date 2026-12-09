//// Avatars, Bluesky style: a circle for people, a rounded square for feeds
//// and bots. With no picture (or while it loads, or if it fails) the
//// person's initials show on a tint of the role's colour.
////
//// ```gleam
//// avatar.avatar([avatar.large()], src: "/alice.jpg", name: "Alice Liddell")
//// avatar.initials([avatar.feed(), role.accent()], name: "Gleam Weekly")
//// avatar.stack([], [
////   avatar.avatar([avatar.small()], src: "/a.jpg", name: "Ada"),
////   avatar.initials([avatar.small()], name: "Grace Hopper"),
//// ])
//// ```
////
//// The avatar is one image to screen readers, named by `name`; the picture
//// and initials inside are hidden.
////
//// Sizes: `tiny` 24px, `small` 32px, `medium` 42px (default), `large` 56px,
//// `huge` 80px.

import gleam/list
import gleam/string
import lustre/attribute.{type Attribute, class}
import lustre/element.{type Element}
import lustre/element/html

/// A picture, with the initials of `name` underneath for while it loads or
/// if it fails.
pub fn avatar(
  attributes: List(Attribute(msg)),
  src src: String,
  name name: String,
) -> Element(msg) {
  html.span(root(attributes, name), [
    fallback(name),
    html.img([
      class("ui-avatar-image"),
      attribute.src(src),
      // The root carries the name; an empty alt also hides the broken-image
      // icon, so the initials show through if the picture fails.
      attribute.alt(""),
      attribute.attribute("loading", "lazy"),
      attribute.attribute("decoding", "async"),
    ]),
  ])
}

/// Initials only, for someone without a picture.
pub fn initials(
  attributes: List(Attribute(msg)),
  name name: String,
) -> Element(msg) {
  html.span(root(attributes, name), [fallback(name)])
}

fn root(
  attributes: List(Attribute(msg)),
  name: String,
) -> List(Attribute(msg)) {
  [
    class("ui-avatar"),
    attribute.role("img"),
    attribute.aria_label(name),
    ..attributes
  ]
}

fn fallback(name: String) -> Element(msg) {
  html.span([class("ui-avatar-fallback"), attribute.aria_hidden(True)], [
    html.text(initials_of(name)),
  ])
}

/// Up to two initials from a name: "Alice Liddell" → "AL", "@bsky.app" → "B".
/// Words that start with something other than a letter or digit are skipped.
pub fn initials_of(name: String) -> String {
  name
  |> string.replace("@", " ")
  |> string.replace(".", " ")
  |> string.split(" ")
  |> list.filter_map(fn(word) {
    case string.first(word) {
      Ok(char) ->
        case is_alphanumeric(char) {
          True -> Ok(string.uppercase(char))
          False -> Error(Nil)
        }
      Error(_) -> Error(Nil)
    }
  })
  |> fn(letters) {
    case letters, string.contains(name, " ") {
      // A handle like "alice.example.social" gives one initial, not "ABS".
      [first, ..], False -> first
      [first, second, ..], True -> first <> second
      [first], True -> first
      [], _ -> ""
    }
  }
}

fn is_alphanumeric(char: String) -> Bool {
  string.lowercase(char) != string.uppercase(char)
  || string.contains("0123456789", char)
}

/// Overlapping avatars, each ringed in the page colour, e.g. "followed by".
/// Give it an `aria-label` when the group means something together.
pub fn stack(
  attributes: List(Attribute(msg)),
  avatars: List(Element(msg)),
) -> Element(msg) {
  html.span([class("ui-avatar-stack"), ..attributes], avatars)
}

// SHAPES ----------------------------------------------------------------------

/// A circle: for people. The default.
pub fn person() -> Attribute(msg) {
  class("ui-avatar-person")
}

/// A rounded square, for a feed or a list.
pub fn feed() -> Attribute(msg) {
  class("ui-avatar-square")
}

/// A rounded square, for a bot or labeller account.
pub fn bot() -> Attribute(msg) {
  class("ui-avatar-square")
}

// SIZES -----------------------------------------------------------------------

/// 24px.
pub fn tiny() -> Attribute(msg) {
  class("ui-avatar-tiny")
}

/// 32px.
pub fn small() -> Attribute(msg) {
  class("ui-avatar-small")
}

/// 42px, the default.
pub fn medium() -> Attribute(msg) {
  class("ui-avatar-medium")
}

/// 56px.
pub fn large() -> Attribute(msg) {
  class("ui-avatar-large")
}

/// 80px, for profile headers.
pub fn huge() -> Attribute(msg) {
  class("ui-avatar-huge")
}

// STATUS ----------------------------------------------------------------------

/// A green dot at the bottom right, for someone online or live. The dot is
/// visual only: say "online" in text nearby, or in `name`.
pub fn online(is_online: Bool) -> Attribute(msg) {
  case is_online {
    True -> class("ui-avatar-online")
    False -> attribute.none()
  }
}
