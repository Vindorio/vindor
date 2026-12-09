import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/avatar
import ui_system/role

pub fn avatar_default_test() {
  avatar.avatar([], src: "/alice.jpg", name: "Alice Liddell")
  |> element.to_string
  |> birdie.snap(title: "avatar default")
}

pub fn avatar_variants_test() {
  html.div([], [
    avatar.initials(
      [avatar.feed(), avatar.small(), role.accent()],
      name: "Gleam Weekly",
    ),
    avatar.initials(
      [avatar.bot(), avatar.huge(), avatar.online(True)],
      name: "@moderation.bsky.app",
    ),
    avatar.avatar(
      [avatar.tiny(), avatar.online(False)],
      src: "/b.png",
      name: "Bob",
    ),
  ])
  |> element.to_string
  |> birdie.snap(title: "avatar variants")
}

pub fn avatar_stack_test() {
  avatar.stack([attribute.aria_label("Followed by 2 people")], [
    avatar.avatar([avatar.small()], src: "/a.jpg", name: "Ada"),
    avatar.initials([avatar.small()], name: "Grace Hopper"),
  ])
  |> element.to_string
  |> birdie.snap(title: "avatar stack")
}

pub fn initials_of_test() {
  assert avatar.initials_of("Alice Liddell") == "AL"
  assert avatar.initials_of("alice") == "A"
  assert avatar.initials_of("alice.bsky.social") == "A"
  assert avatar.initials_of("@bsky.app") == "B"
  assert avatar.initials_of("Ada King Lovelace") == "AK"
  assert avatar.initials_of("  ") == ""
  assert avatar.initials_of("Émile (bot)") == "É"
}
