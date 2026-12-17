//// Reading the Jetstream address and its cursor.

import gleam/option.{None, Some}
import vindor_core/atproto/jetstream

pub fn subscribe_url_rewinds_cursor_test() {
  let url =
    jetstream.subscribe_url(
      stream: "ws://localhost:2583/subscribe",
      collections: ["io.vindor.teaming.*"],
      cursor: Some(10_000_000),
    )
  assert url
    == "ws://localhost:2583/subscribe?wantedCollections=io.vindor.teaming.*&cursor=5000000"
  assert jetstream.subscribe_url(
      stream: "wss://pds.vindor.io/subscribe",
      collections: ["io.vindor.teaming.*"],
      cursor: None,
    )
    == "wss://pds.vindor.io/subscribe?wantedCollections=io.vindor.teaming.*"
}
