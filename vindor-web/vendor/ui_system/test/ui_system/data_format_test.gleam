import ui_system/internal/data_format

pub fn fixed_test() {
  assert data_format.fixed(4.25, 1) == "4.3"
  assert data_format.fixed(-12.25, 1) == "-12.3"
  assert data_format.fixed(-0.04, 1) == "0.0"
  assert data_format.fixed(3.0, 0) == "3"
  assert data_format.fixed(0.05, 2) == "0.05"
}

pub fn number_test() {
  assert data_format.number(50.0) == "50"
  assert data_format.number(93.3333) == "93.33"
  assert data_format.number(0.5) == "0.5"
  assert data_format.number(-0.001) == "0"
}

pub fn percent_test() {
  assert data_format.percent(0.724) == "72%"
  assert data_format.percent(1.0) == "100%"
}
