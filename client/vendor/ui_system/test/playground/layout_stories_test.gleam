import birdie
import gleam/list
import gleam/string
import lustre/element
import playground/stories/layout
import playground/story

/// Every layout story renders with its default values, and its code snippet
/// for those values is what we expect.
pub fn layout_story_code_test() {
  layout.stories()
  |> list.map(fn(s) {
    let values = story.defaults(s)
    let _ = element.to_string(s.render(values))
    "// " <> s.id <> "\n" <> s.code(values)
  })
  |> string.join("\n\n")
  |> birdie.snap(title: "layout story code")
}
