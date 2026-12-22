//// The follow record for open-alternatives entries: a good one reads, one
//// whose subject is not a web page is refused.

import gleam/dynamic
import vindor_core/atproto/teaming

fn record(subject: String) -> dynamic.Dynamic {
  dynamic.properties([
    #(dynamic.string("subject"), dynamic.string(subject)),
    #(dynamic.string("intent"), dynamic.string("follow")),
    #(dynamic.string("createdAt"), dynamic.string("2026-12-22T10:00:00Z")),
  ])
}

pub fn a_follow_of_an_entry_page_reads_test() {
  let url = "https://wecouldhavebuiltthat.github.io/alternatives/example-co/"
  assert teaming.follow(record(url))
    == Ok(teaming.Follow(
      subject: url,
      intent: "follow",
      created_at: "2026-12-22T10:00:00Z",
    ))
}

pub fn a_follow_whose_subject_is_an_at_uri_is_refused_test() {
  assert teaming.follow(record(
      "at://did:plc:abc/io.vindor.teaming.lookingFor/3k",
    ))
    == Error(Nil)
}
