//// The UEI check: a good one passes trimmed and in capitals, and each kind
//// of mistake gets its own plain words. And the company the page sends.

import gleam/json
import gleam/option.{None, Some}
import vindor_core/api/company
import vindor_core/uei

pub fn a_good_uei_passes_trimmed_and_in_capitals_test() {
  let assert Ok(found) = uei.check("  abcdefgh1234 ")
  assert uei.to_string(found) == "ABCDEFGH1234"
}

pub fn a_uei_of_the_wrong_length_says_how_long_it_is_test() {
  assert uei.check("ABCDEFGH123") == Error(uei.WrongLength(11))
  assert uei.problem_message(uei.WrongLength(11))
    == "A UEI is 12 letters and numbers; this one has 11."
  assert uei.check("") == Error(uei.WrongLength(0))
}

pub fn a_uei_with_a_dash_or_space_inside_is_refused_test() {
  assert uei.check("ABCD-FGH1234") == Error(uei.NotLettersAndNumbers)
  assert uei.check("ABCD FGH1234") == Error(uei.NotLettersAndNumbers)
}

pub fn a_uei_never_uses_i_or_o_test() {
  assert uei.check("ABCDEFGHI234") == Error(uei.UsesIOrO)
  assert uei.check("abcdefgho234") == Error(uei.UsesIOrO)
  assert uei.problem_message(uei.UsesIOrO)
    == "A UEI never uses the letters I or O."
}

pub fn a_uei_never_starts_with_zero_test() {
  assert uei.check("0BCDEFGH1234") == Error(uei.StartsWithZero)
}

/// NAICS codes typed with commas, spaces or both come apart the same way.
pub fn naics_codes_split_on_commas_and_spaces_test() {
  assert company.split_naics("541511, 541512 238210,,")
    == ["541511", "541512", "238210"]
  assert company.split_naics("  ") == []
}

/// A company survives the trip from the page to the server and back.
pub fn a_company_reads_back_from_its_json_test() {
  let c =
    company.Company(
      legal_name: "Acme Cabling LLC",
      uei: Some("ABCDEFGH1234"),
      cage: None,
      naics: ["238210"],
      website: Some("https://acme.example"),
      at_uri: None,
    )
  let text = json.to_string(company.answer_to_json(Some(c)))
  assert json.parse(text, company.answer_decoder()) == Ok(Some(c))
  let none = json.to_string(company.answer_to_json(None))
  assert json.parse(none, company.answer_decoder()) == Ok(None)
}
