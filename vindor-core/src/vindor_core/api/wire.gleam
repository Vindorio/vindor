//// Small pieces every wire decoder shares.

import gleam/dynamic/decode
import gleam/int

/// A JSON number. The server may write `3` where it means `3.0`.
pub fn number() -> decode.Decoder(Float) {
  decode.one_of(decode.float, [decode.int |> decode.map(int.to_float)])
}
