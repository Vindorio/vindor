//// Tests for `rde/save`: round-tripping execution state and the reactive
//// store through JSON persistence.

import gleam/dict
import rde/doc.{BlockId, Name}
import rde/exec
import rde/save.{Progress}

pub fn progress_round_trips_through_json_test() {
  let progress =
    Progress(
      schema: 1,
      doc_id: "squares",
      inputs: dict.from_list([#(Name("n"), exec.VInt(5))]),
      edits: dict.from_list([
        #(BlockId("loop-squares"), "squares = [i for i in range(1, n+1)]"),
      ]),
    )
  let assert Ok(round_tripped) = save.decode_string(save.encode(progress))
  assert round_tripped == progress
}

pub fn a_fresh_reload_starts_from_saved_inputs_and_edits_only_test() {
  // Node states and kernel values are never saved: PRD section 7, "rebuilt on load".
  let progress =
    Progress(
      schema: 1,
      doc_id: "squares",
      inputs: dict.new(),
      edits: dict.new(),
    )
  let assert Ok(round_tripped) = save.decode_string(save.encode(progress))
  assert round_tripped.inputs == dict.new()
  assert round_tripped.edits == dict.new()
}
