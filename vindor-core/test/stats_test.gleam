//// Stats math and the catalog's checks.

import gleam/float
import gleam/list
import gleam/string
import vindor_core/stats/catalog
import vindor_core/stats/math

/// Close enough for a statistic printed to four places.
fn near(got: Result(Float, Nil), want: Float) -> Bool {
  case got {
    Ok(x) -> float.absolute_value(x -. want) <. 0.000001
    Error(Nil) -> False
  }
}

pub fn quantile_interpolates_test() {
  let xs = [4.0, 1.0, 3.0, 2.0]
  assert near(math.quantile(xs, 0.5), 2.5)
  assert near(math.quantile(xs, 0.25), 1.75)
  assert near(math.quantile(xs, 0.9), 3.7)
  assert math.quantile([], 0.5) == Error(Nil)
  // Of 1, 2, 3, 4: two are above 2 and one is below.
  assert math.share_above(xs, 2.0) == Ok(0.5)
  assert math.share_below(xs, 2.0) == Ok(0.25)
  assert math.share_above([], 2.0) == Error(Nil)
}

pub fn spread_of_bids_test() {
  let xs = [2.0, 4.0, 4.0, 4.0, 5.0, 5.0, 7.0, 9.0]
  assert near(math.sample_sd(xs), 2.13809)
  assert near(math.cv(xs), 0.427618)

  let three = [110.0, 100.0, 120.0]
  assert near(math.cv(three), 0.090909)
  assert near(math.relative_distance(three), 1.414214)
  assert near(math.money_left(three), 0.1)

  let four = [100.0, 104.0, 110.0, 116.0]
  assert near(math.cv(four), 0.065116)
  assert near(math.relative_distance(four), 0.666667)
  assert near(math.money_left(four), 0.04)
}

/// Too few bids, or losing bids that are all equal, give no number at all.
pub fn undefined_statistics_are_errors_test() {
  assert math.relative_distance([100.0, 110.0]) == Error(Nil)
  assert math.relative_distance([100.0, 110.0, 110.0]) == Error(Nil)
  assert math.money_left([100.0]) == Error(Nil)
  assert math.money_left([0.0, 10.0]) == Error(Nil)
  assert math.sample_sd([5.0]) == Error(Nil)
}

pub fn first_digit_test() {
  assert math.first_digit(0.0375) == Ok(3)
  assert math.first_digit(300.0) == Ok(3)
  assert math.first_digit(9.99) == Ok(9)
  assert math.first_digit(1000.0) == Ok(1)
  assert math.first_digit(0.3) == Ok(3)
  assert math.first_digit(0.0) == Error(Nil)
  assert math.first_digit(-4.0) == Error(Nil)
}

pub fn benford_test() {
  let expected = [
    0.30103, 0.176091, 0.124939, 0.09691, 0.079181, 0.066947, 0.057992, 0.051153,
    0.045757,
  ]
  list.index_map(expected, fn(want, i) {
    assert near(Ok(math.benford_expected(i + 1)), want)
  })
  let assert Ok(flat) = math.benford(list.repeat(100, 9))
  assert flat.n == 900
  assert float.absolute_value(flat.chi_square -. 361.5285) <. 0.0001
  assert near(Ok(flat.mad), 0.059717)
  assert math.benford([1, 2, 3]) == Error(Nil)
  assert math.benford(list.repeat(0, 9)) == Error(Nil)
  // The gap chance alone gives: it shrinks with the square root of n.
  assert near(math.benford_chance_mad(1000), 0.007426518)
  assert near(math.benford_chance_mad(9), 0.078282377)
  assert math.benford_chance_mad(0) == Error(Nil)
  // The ranges attributed to Nigrini, at their edges.
  assert math.nigrini_band(0.0059) == "close conformity"
  assert math.nigrini_band(0.006) == "acceptable conformity"
  assert math.nigrini_band(0.012) == "marginally acceptable conformity"
  assert math.nigrini_band(0.015) == "nonconformity"
}

pub fn unbalance_index_test() {
  let assert Ok(#(overall, index)) =
    math.unbalance([
      #(100.0, 12.0, 10.0),
      #(50.0, 30.0, 40.0),
      #(10.0, 500.0, 100.0),
    ])
  assert near(Ok(overall), 1.925)
  assert near(Ok(index), 0.828083)
  // Every item marked up by the same factor is perfectly balanced.
  let assert Ok(#(_, even)) =
    math.unbalance([#(3.0, 20.0, 10.0), #(7.0, 8.0, 4.0)])
  assert near(Ok(even), 0.0)
  assert math.unbalance([#(1.0, 5.0, 0.0)]) == Error(Nil)
}

pub fn histogram_and_range_test() {
  assert math.histogram([0.01, 0.02, 0.05, 0.9], [0.0, 0.02, 0.04]) == [1, 1, 2]
  assert math.upto(1, 4) == [1, 2, 3, 4]
}

/// Nothing gets on a page without a source, and nothing is deferred without
/// a reason.
pub fn catalog_facts_are_checked_or_deferred_test() {
  let sources = catalog.sources()
  assert sources != []
  list.each(sources, fn(source) {
    assert source.id != "" && source.name != ""
    assert string.starts_with(source.url, "https://")
    case source.verdict {
      catalog.Confirmed -> Nil
      catalog.Corrected(note)
      | catalog.Partly(note)
      | catalog.Unverified(note:, ..)
      | catalog.SelfDescribed(note:, ..) -> {
        assert note != ""
      }
    }
    list.each(source.facts, fn(fact) {
      case fact.value {
        catalog.Verified(value:, source_url:) -> {
          assert value != ""
          assert string.starts_with(source_url, "https://")
        }
        catalog.Observed(published:, source_url:, host:, seen:) -> {
          assert published != "" && host != ""
          assert string.starts_with(source_url, "https://")
          // The catalog itself never claims to have seen a pull.
          assert seen == Error(Nil)
        }
        catalog.Deferred(reason:, also:, needs:) -> {
          assert reason != "" && also != "" && needs != ""
        }
      }
    })
  })
  // Source ids are unique, and only sources that need no key are pulled live.
  let ids = list.map(sources, fn(s) { s.id })
  assert list.unique(ids) == ids
  list.each(sources, fn(s) {
    case s.live, s.access {
      True, catalog.Open(_) -> Nil
      True, _ -> panic as "a live source must be open"
      False, _ -> Nil
    }
  })
}

/// Every deferred fact and unverified source is on the review list.
pub fn deferred_items_reach_the_review_queue_test() {
  let reviews = catalog.reviews()
  let ids = list.map(reviews, fn(r) { r.id })
  assert list.unique(ids) == ids
  let open =
    list.flat_map(catalog.sources(), fn(s) {
      list.filter(s.facts, fn(f) {
        case f.value {
          catalog.Deferred(..) | catalog.Observed(..) -> True
          catalog.Verified(..) -> False
        }
      })
    })
  let unverified =
    list.filter(catalog.sources(), fn(s) {
      case s.verdict {
        catalog.Unverified(..) | catalog.SelfDescribed(..) -> True
        _ -> False
      }
    })
  let from_sources = list.filter(reviews, fn(r) { r.kind == "source" })
  // Four facts were open questions once and are now read at their source:
  // they stay on the list, as in the app.
  let settled = list.filter(from_sources, fn(r) { r.outcome == catalog.InApp })
  assert list.length(settled) == 4
  assert list.length(from_sources)
    == list.length(open) + list.length(unverified) + 4
  // Whatever is left out says why, twice, and what would change it; what
  // is in the app says where.
  list.each(reviews, fn(r) {
    assert r.title != ""
    case r.outcome {
      catalog.LeftOut -> {
        let assert [first, second, ..] = r.reasons
        assert first != "" && second != "" && r.needs != ""
      }
      catalog.InApp -> {
        assert r.links != []
      }
      catalog.Handled | catalog.Yours -> Nil
    }
    list.each(r.links, fn(link) {
      assert link.0 != "" && string.starts_with(link.1, "/stats")
    })
  })
}
