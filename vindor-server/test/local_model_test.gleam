//// The local model server interface's arithmetic. Nothing here calls a
//// model — the smoke test that does is `make model-server-health`
//// (docs/local-model-server.md).

import gleam/string
import vindor/matching/local_model as model

pub fn chat_body_carries_the_model_system_and_user_text_test() {
  let body = model.chat_body("gemma4:e2b", 16, "Be terse.", "Hello")
  assert string.contains(body, "\"model\":\"gemma4:e2b\"")
  assert string.contains(body, "\"max_tokens\":16")
  assert string.contains(body, "\"temperature\":0.0")
  assert string.contains(body, "\"reasoning_effort\":\"none\"")
  assert string.contains(body, "Be terse.")
  assert string.contains(body, "Hello")
}

pub fn parse_percent_reads_a_number_as_a_probability_test() {
  assert model.parse_percent("85") == Ok(0.85)
  assert model.parse_percent("Probability: 7.5%") == Ok(0.075)
  assert model.parse_percent(" 100\n") == Ok(1.0)
}

pub fn parse_percent_rejects_text_with_no_number_or_over_100_test() {
  assert model.parse_percent("same") == Error(Nil)
  assert model.parse_percent("250") == Error(Nil)
}

pub fn parse_chat_reads_the_reply_text_and_prompt_tokens_test() {
  let body =
    "{\"choices\":[{\"message\":{\"content\":\"92\"}}],\"usage\":{\"prompt_tokens\":88}}"
  assert model.parse_chat(body) == Ok(#("92", 88))
}

pub fn parse_chat_defaults_prompt_tokens_to_zero_when_absent_test() {
  assert model.parse_chat("{\"choices\":[{\"message\":{\"content\":\"3\"}}]}")
    == Ok(#("3", 0))
}

pub fn parse_chat_rejects_a_reply_with_no_choices_test() {
  assert model.parse_chat("{\"error\":\"no\"}") == Error(Nil)
}

pub fn models_url_turns_chat_completions_into_models_test() {
  assert model.models_url("http://127.0.0.1:11434/v1/chat/completions")
    == "http://127.0.0.1:11434/v1/models"
}

pub fn models_url_appends_when_the_url_has_no_chat_completions_suffix_test() {
  assert model.models_url("http://127.0.0.1:11434/v1")
    == "http://127.0.0.1:11434/v1/models"
}
