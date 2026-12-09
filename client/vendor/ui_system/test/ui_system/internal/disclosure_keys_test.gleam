import ui_system/internal/disclosure_attr
import ui_system/internal/disclosure_keys.{
  Both, First, Horizontal, Last, Next, Prev, Vertical,
}

pub fn key_to_move_test() {
  assert disclosure_keys.key_to_move("ArrowRight", Horizontal) == Ok(Next)
  assert disclosure_keys.key_to_move("ArrowLeft", Horizontal) == Ok(Prev)
  assert disclosure_keys.key_to_move("ArrowDown", Horizontal) == Error(Nil)
  assert disclosure_keys.key_to_move("ArrowDown", Vertical) == Ok(Next)
  assert disclosure_keys.key_to_move("ArrowUp", Vertical) == Ok(Prev)
  assert disclosure_keys.key_to_move("ArrowRight", Vertical) == Error(Nil)
  assert disclosure_keys.key_to_move("ArrowUp", Both) == Ok(Prev)
  assert disclosure_keys.key_to_move("Home", Vertical) == Ok(First)
  assert disclosure_keys.key_to_move("End", Horizontal) == Ok(Last)
  assert disclosure_keys.key_to_move("Enter", Both) == Error(Nil)
}

pub fn step_test() {
  assert disclosure_keys.step(0, 3, Next, True) == 1
  assert disclosure_keys.step(2, 3, Next, True) == 0
  assert disclosure_keys.step(2, 3, Next, False) == 2
  assert disclosure_keys.step(0, 3, Prev, True) == 2
  assert disclosure_keys.step(0, 3, Prev, False) == 0
  assert disclosure_keys.step(1, 3, First, False) == 0
  assert disclosure_keys.step(1, 3, Last, False) == 2
  assert disclosure_keys.step(0, 0, Next, True) == 0
}

pub fn step_enabled_test() {
  let disabled = [False, True, False, True]
  assert disclosure_keys.step_enabled(0, disabled, Next, True) == 2
  assert disclosure_keys.step_enabled(2, disabled, Next, True) == 0
  assert disclosure_keys.step_enabled(2, disabled, Next, False) == 2
  assert disclosure_keys.step_enabled(0, disabled, Prev, True) == 2
  assert disclosure_keys.step_enabled(2, disabled, Last, True) == 2
  assert disclosure_keys.step_enabled(2, [True, False, True], First, True) == 1
  assert disclosure_keys.step_enabled(1, [True, False, True], Next, True) == 1
}

pub fn attr_list_round_trip_test() {
  let values = ["a", "b, c", "d \"e\""]
  assert disclosure_attr.decode_list(disclosure_attr.encode_list(values))
    == Ok(values)
  assert disclosure_attr.decode_list("") == Error(Nil)
  assert disclosure_attr.decode_list("[]") == Ok([])
  assert disclosure_attr.decode_bool("true") == Ok(True)
  assert disclosure_attr.decode_bool("") == Error(Nil)
  assert disclosure_attr.toggle_in(["a", "b"], "a") == ["b"]
  assert disclosure_attr.toggle_in(["a"], "b") == ["a", "b"]
}
