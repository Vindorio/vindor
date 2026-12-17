import birdie
import gleam/list
import gleam/string
import lustre/element
import playground/stories/forms
import playground/story

/// Every Forms story renders with its default values, and its code snippet
/// for those values is stable.
pub fn forms_story_code_test() {
  forms.stories()
  |> list.map(fn(s) {
    let values = story.defaults(s)
    let _ = element.to_string(s.render(values))
    "// " <> s.id <> "\n" <> s.code(values)
  })
  |> string.join("\n\n")
  |> birdie.snap(title: "forms story code")
}
