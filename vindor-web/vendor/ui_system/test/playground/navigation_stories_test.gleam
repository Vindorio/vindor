import birdie
import gleam/list
import gleam/string
import lustre/element
import playground/stories/navigation
import playground/story

/// The stepper and app bar stories render with their default values, and
/// their code snippets for those values are stable.
pub fn navigation_story_code_test() {
  navigation.stories()
  |> list.map(fn(s) {
    let values = story.defaults(s)
    let _ = element.to_string(s.render(values))
    "// " <> s.id <> "\n" <> s.code(values)
  })
  |> string.join("\n\n")
  |> birdie.snap(title: "navigation story code")
}
