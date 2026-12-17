import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/role
import ui_system/spinner

pub fn spinner_default_test() {
  spinner.spinner([])
  |> element.to_string
  |> birdie.snap(title: "spinner default")
}

pub fn spinner_variants_test() {
  html.div([], [
    spinner.spinner([spinner.tiny(), spinner.label("Loading replies")]),
    spinner.spinner([spinner.large(), role.base()]),
    spinner.spinner([spinner.xlarge(), spinner.inherit()]),
  ])
  |> element.to_string
  |> birdie.snap(title: "spinner variants")
}

pub fn progress_test() {
  html.div([], [
    spinner.progress([attribute.aria_label("Uploading")], 0.4),
    spinner.progress([spinner.thin(), role.success()], 1.5),
    spinner.indeterminate([spinner.thick(), attribute.aria_label("Loading")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "progress bars")
}
