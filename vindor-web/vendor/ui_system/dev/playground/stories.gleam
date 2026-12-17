import gleam/list
import playground/stories/actions
import playground/stories/data
import playground/stories/demos
import playground/stories/disclosure
import playground/stories/feedback
import playground/stories/forms
import playground/stories/foundations
import playground/stories/layout
import playground/stories/motion
import playground/stories/navigation
import playground/stories/overlays
import playground/story.{type Story}

pub fn all() -> List(Story) {
  list.flatten([
    foundations.stories(),
    actions.stories(),
    navigation.stories(),
    layout.stories(),
    feedback.stories(),
    forms.stories(),
    data.stories(),
    disclosure.stories(),
    motion.stories(),
    overlays.stories(),
    demos.stories(),
  ])
}
