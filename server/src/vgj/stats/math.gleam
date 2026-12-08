//// The statistics, as pure functions. Each one returns an error instead of
//// a number when the number is not defined (too few bids, a zero divisor),
//// so a page can never print a made-up value.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string

pub fn sum(xs: List(Float)) -> Float {
  list.fold(xs, 0.0, fn(total, x) { total +. x })
}

pub fn mean(xs: List(Float)) -> Result(Float, Nil) {
  case xs {
    [] -> Error(Nil)
    _ -> Ok(sum(xs) /. int.to_float(list.length(xs)))
  }
}

/// The sample standard deviation (divides by n - 1). Needs two values.
pub fn sample_sd(xs: List(Float)) -> Result(Float, Nil) {
  let n = list.length(xs)
  use <- guard(n >= 2)
  use m <- result.try(mean(xs))
  let squares =
    list.fold(xs, 0.0, fn(total, x) { total +. { x -. m } *. { x -. m } })
  float.square_root(squares /. int.to_float(n - 1))
}

/// The value a share `p` (0 to 1) of the way through the sorted list, with
/// linear interpolation between neighbours: the usual spreadsheet quantile.
pub fn quantile(xs: List(Float), p: Float) -> Result(Float, Nil) {
  let sorted = list.sort(xs, float.compare)
  let n = list.length(sorted)
  use <- guard(n >= 1 && p >=. 0.0 && p <=. 1.0)
  let position = p *. int.to_float(n - 1)
  let below = float.truncate(position)
  let part = position -. int.to_float(below)
  case list.drop(sorted, below) {
    [a, b, ..] -> Ok(a +. part *. { b -. a })
    [a] -> Ok(a)
    [] -> Error(Nil)
  }
}

pub fn median(xs: List(Float)) -> Result(Float, Nil) {
  quantile(xs, 0.5)
}

/// Coefficient of variation: sample standard deviation over the mean.
pub fn cv(xs: List(Float)) -> Result(Float, Nil) {
  use m <- result.try(mean(xs))
  use <- guard(m >. 0.0)
  use sd <- result.try(sample_sd(xs))
  Ok(sd /. m)
}

/// Money left on the table: how far the second lowest bid sits above the
/// lowest, as a share of the lowest. Needs two bids.
pub fn money_left(bids: List(Float)) -> Result(Float, Nil) {
  case list.sort(bids, float.compare) {
    [b1, b2, ..] if b1 >. 0.0 -> Ok({ b2 -. b1 } /. b1)
    _ -> Error(Nil)
  }
}

/// Relative distance: the gap between the two lowest bids over the sample
/// standard deviation of the losing bids. Needs three bids, and losing bids
/// that are not all equal.
pub fn relative_distance(bids: List(Float)) -> Result(Float, Nil) {
  case list.sort(bids, float.compare) {
    [b1, b2, _, ..] as sorted -> {
      use sd <- result.try(sample_sd(list.drop(sorted, 1)))
      use <- guard(sd >. 0.0)
      Ok({ b2 -. b1 } /. sd)
    }
    _ -> Error(Nil)
  }
}

/// The first significant digit of a positive number: 0.0375 -> 3. Read from
/// the number's text, so 0.3 can't turn into 2.9999 on the way.
pub fn first_digit(x: Float) -> Result(Int, Nil) {
  use <- guard(x >. 0.0)
  float.to_string(x)
  |> string.to_graphemes
  |> list.find_map(fn(c) {
    case int.parse(c) {
      Ok(d) if d >= 1 -> Ok(d)
      _ -> Error(Nil)
    }
  })
}

/// Benford's law: the share of numbers expected to start with digit `d`.
pub fn benford_expected(d: Int) -> Float {
  let assert Ok(ln) = float.logarithm(1.0 +. 1.0 /. int.to_float(d))
  let assert Ok(ln10) = float.logarithm(10.0)
  ln /. ln10
}

pub type Benford {
  Benford(
    n: Int,
    /// Observed share for digits 1 to 9.
    observed: List(Float),
    /// Pearson's chi-square against Benford's shares, 8 degrees of freedom.
    chi_square: Float,
    /// Mean absolute deviation between observed and expected shares.
    mad: Float,
  )
}

/// `counts` is how many numbers start with 1, 2, … 9.
pub fn benford(counts: List(Int)) -> Result(Benford, Nil) {
  let n = int.sum(counts)
  use <- guard(list.length(counts) == 9 && n > 0)
  let total = int.to_float(n)
  let pairs =
    list.index_map(counts, fn(count, i) {
      #(int.to_float(count), benford_expected(i + 1))
    })
  let chi_square =
    list.fold(pairs, 0.0, fn(acc, pair) {
      let expected = pair.1 *. total
      acc +. { pair.0 -. expected } *. { pair.0 -. expected } /. expected
    })
  let mad =
    list.fold(pairs, 0.0, fn(acc, pair) {
      acc +. float.absolute_value(pair.0 /. total -. pair.1)
    })
    /. 9.0
  Ok(Benford(
    n:,
    observed: list.map(pairs, fn(pair) { pair.0 /. total }),
    chi_square:,
    mad:,
  ))
}

/// The gap from Benford's law that `n` numbers drawn from the law itself
/// would show on average: for each digit the expected distance between an
/// observed share and its true share p is about sqrt(2·p·(1−p) ÷ (π·n)),
/// and this is the mean of that over the nine digits. Compare a measured
/// `Benford.mad` with it before reading anything into the gap.
pub fn benford_chance_mad(n: Int) -> Result(Float, Nil) {
  use <- guard(n > 0)
  let pi = 3.141592653589793
  let per_digit =
    upto(1, 9)
    |> list.filter_map(fn(d) {
      let p = benford_expected(d)
      float.square_root(2.0 *. p *. { 1.0 -. p } /. { pi *. int.to_float(n) })
    })
  mean(per_digit)
}

/// Where a Benford gap falls in the ranges attributed to Nigrini (2012) for
/// first digits: under 0.006, 0.006 to 0.012, 0.012 to 0.015, and above.
pub fn nigrini_band(mad: Float) -> String {
  case mad <. 0.006, mad <. 0.012, mad <. 0.015 {
    True, _, _ -> "close conformity"
    _, True, _ -> "acceptable conformity"
    _, _, True -> "marginally acceptable conformity"
    _, _, _ -> "nonconformity"
  }
}

/// The share of `values` that are larger than `x`. With spreads, "this
/// letting is tighter than that share of lettings".
pub fn share_above(values: List(Float), x: Float) -> Result(Float, Nil) {
  use <- guard(values != [])
  Ok(
    int.to_float(list.count(values, fn(v) { v >. x }))
    /. int.to_float(list.length(values)),
  )
}

/// The share of `values` that are smaller than `x`.
pub fn share_below(values: List(Float), x: Float) -> Result(Float, Nil) {
  use <- guard(values != [])
  Ok(
    int.to_float(list.count(values, fn(v) { v <. x }))
    /. int.to_float(list.length(values)),
  )
}

/// How unevenly a bid is priced against the engineer's estimate. Each item is
/// #(quantity, bid unit price, estimate unit price). For each item the bid's
/// ratio to the estimate is compared with the ratio for the whole bid `R`;
/// the index is the estimate-weighted mean of |ln(r / R)|. 0 means every item
/// is marked up by the same factor. Returns #(R, index).
pub fn unbalance(
  items: List(#(Float, Float, Float)),
) -> Result(#(Float, Float), Nil) {
  let usable =
    list.filter(items, fn(i) { i.0 >. 0.0 && i.1 >. 0.0 && i.2 >. 0.0 })
  let estimate = sum(list.map(usable, fn(i) { i.0 *. i.2 }))
  let bid = sum(list.map(usable, fn(i) { i.0 *. i.1 }))
  use <- guard(estimate >. 0.0 && bid >. 0.0)
  let overall = bid /. estimate
  let index =
    list.fold(usable, 0.0, fn(acc, i) {
      let weight = i.0 *. i.2 /. estimate
      let assert Ok(ln) = float.logarithm(i.1 /. i.2 /. overall)
      acc +. weight *. float.absolute_value(ln)
    })
  Ok(#(overall, index))
}

/// Count values into bins. `edges` are the lower bounds, ascending; a value
/// goes in the last bin whose bound it reaches. Values below the first bound
/// are dropped.
pub fn histogram(xs: List(Float), edges: List(Float)) -> List(Int) {
  let bounds = list.append(list.drop(edges, 1), [1.0e308])
  list.map(list.zip(edges, bounds), fn(bin) {
    list.count(xs, fn(x) { x >=. bin.0 && x <. bin.1 })
  })
}

/// The whole numbers from `first` to `last`, both included, ascending.
pub fn upto(first: Int, last: Int) -> List(Int) {
  int.range(from: last, to: first - 1, with: [], run: list.prepend)
}

fn guard(ok: Bool, then: fn() -> Result(a, Nil)) -> Result(a, Nil) {
  case ok {
    True -> then()
    False -> Error(Nil)
  }
}
