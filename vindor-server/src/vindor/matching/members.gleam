//// Members as partners: the businesses the matcher and the partner search
//// choose from.
////
//// The teaming board (`vindor/atproto/board`) knows who the members are:
//// active accounts with a valid profile. `sync` copies them into the
//// `partners` table, where matching already looks, and takes out anyone
//// who has left. While the board has no members, the made-up sample stays.

import gleam/json
import gleam/list
import gleam/option
import sqlight.{type Connection}
import vindor/atproto/board
import vindor/db
import vindor/embed/model2vec.{type Model}

/// Bring the partner pool in line with the board. Cheap to call on every
/// request: it does nothing unless the members have changed since last time.
pub fn sync(conn: Connection, model: Model) -> Nil {
  let changed = db.setting(conn, "members_changed", "0")
  case changed == db.setting(conn, "members_synced", "") {
    True -> Nil
    False -> {
      let members = list.map(board.members(conn), to_partner)
      let pooled = db.network_partners(conn)
      list.each(members, fn(p) {
        let text = db.partner_to_json(p) |> json.to_string
        case list.key_find(pooled, p.did) == Ok(text) {
          True -> Nil
          False -> db.put_network_partner(conn, p)
        }
      })
      list.each(pooled, fn(row) {
        case list.any(members, fn(p) { p.did == row.0 }) {
          True -> Nil
          False -> db.drop_network_partner(conn, row.0)
        }
      })
      let _ = db.embed_missing(conn, model)
      db.set_setting(conn, "members_synced", changed)
    }
  }
}

pub fn to_partner(member: board.Member) -> db.Partner {
  db.Partner(
    did: member.did,
    name: member.profile.name,
    capabilities: option.unwrap(member.profile.capabilities, ""),
    naics: member.profile.naics,
    certifications: member.profile.certifications,
    states: member.profile.states,
    first_contract: option.unwrap(member.profile.first_contract, False),
  )
}
