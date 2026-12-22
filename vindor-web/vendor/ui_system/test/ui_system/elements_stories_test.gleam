import birdie
import gleam/dict
import gleam/list
import gleam/string
import lustre/element
import playground/stories/data
import playground/stories/disclosure
import playground/stories/motion
import playground/stories/overlays
import playground/story

/// Every disclosure, overlay, motion and data story renders with its
/// default values, and again with lustre_ui's API where it has an `api`
/// control. The code snippets for the lustre_ui variants are snapshotted.
pub fn elements_story_code_test() {
  [disclosure.stories(), overlays.stories(), motion.stories(), data.stories()]
  |> list.flatten
  |> list.flat_map(fn(s) {
    let values = story.defaults(s)
    let _ = element.to_string(s.render(values))
    case dict.get(values, "api") {
      Ok(_) -> {
        let values =
          dict.insert(values, "api", lustre_ui_api(s))
          |> dict.insert("state", "uncontrolled")
        let _ = element.to_string(s.render(values))
        ["// " <> s.id <> " (lustre_ui)\n" <> s.code(values)]
      }
      Error(_) -> []
    }
  })
  |> string.join("\n\n")
  |> birdie.snap(title: "elements story lustre_ui code")
}

fn lustre_ui_api(s: story.Story) -> String {
  list.find_map(s.controls, fn(pair) {
    case pair.0 {
      story.Select("api", _, options) ->
        list.find(options, string.contains(_, "lustre_ui"))
      _ -> Error(Nil)
    }
  })
  |> fn(result) {
    case result {
      Ok(option) -> option
      Error(Nil) -> ""
    }
  }
}
