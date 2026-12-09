import birdie
import lustre/element
import ui_system/probability

pub fn probability_list_test() {
  probability.probability([], [
    #("Billing", 0.61),
    #("Bug report", 0.27),
    #("Feature request", 0.12),
  ])
  |> element.to_string
  |> birdie.snap(title: "probability list")
}

pub fn probability_noul_test() {
  probability.noul([], yes: 0.3, no: 0.62, unknown: 0.08)
  |> element.to_string
  |> birdie.snap(title: "probability noul")
}
