//// rde/exec: the cell runtime. Runs a `doc.Cell`'s source against a fresh set of
//// globals built from exactly its declared inputs, the way PRD section 3 describes
//// the kernel's `g = {...}; eval_code_async(code, globals=g)` step.
////
//// NOTE (deviation): the PRD picks Python-via-Pyodide for the real engine (a separate,
//// browser-only concern — "Worker A" in the PRD's parallel-build plan). This card asked
//// for a persistent-context runtime with dependency tracking, testable headless, so cell
//// source here is a small self-contained expression language (assignments, arithmetic,
//// list literals, `range`, list comprehensions, `sum`) instead of Python. Swapping this
//// module for a real Pyodide-backed executor later does not change `rde/graph`,
//// `rde/store` or `rde/engine`: they only depend on `Cell` and `Value`.

import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/string
import rde/doc.{type Cell, type Name, Name}

pub type Value {
  VInt(Int)
  VText(String)
  VBool(Bool)
  VList(List(Value))
}

pub type ExecResult {
  /// One Value per name in `cell.provides`. A name the source never bound is a
  /// `Failed`, the same way the PRD's kernel reports a missing provided name.
  Executed(values: Dict(Name, Value))
  Failed(String)
}

/// Run `cell.source` with `inputs` bound as its globals. `inputs` must already hold
/// exactly `cell.uses` (the engine resolves that from the graph before calling this).
pub fn run(cell: Cell, inputs: Dict(Name, Value)) -> ExecResult {
  let statements =
    cell.source
    |> string.split("\n")
    |> list.map(string.trim)
    |> list.filter(fn(line) { line != "" })

  case run_statements(statements, inputs) {
    Error(msg) -> Failed(msg)
    Ok(env) ->
      case missing_provides(cell.provides, env) {
        [] ->
          Executed(
            dict.filter(env, fn(name, _) { list.contains(cell.provides, name) }),
          )
        [Name(missing), ..] -> Failed("cell did not define '" <> missing <> "'")
      }
  }
}

fn missing_provides(
  provides: List(Name),
  env: Dict(Name, Value),
) -> List(Name) {
  list.filter(provides, fn(name) { !dict.has_key(env, name) })
}

fn run_statements(
  lines: List(String),
  env: Dict(Name, Value),
) -> Result(Dict(Name, Value), String) {
  case lines {
    [] -> Ok(env)
    [line, ..rest] ->
      case string.split_once(line, "=") {
        Error(_) -> Error("not an assignment: " <> line)
        Ok(#(lhs, rhs)) -> {
          let target = Name(string.trim(lhs))
          case eval(string.trim(rhs), env) {
            Error(e) -> Error(e)
            Ok(value) -> run_statements(rest, dict.insert(env, target, value))
          }
        }
      }
  }
}

// --- a tiny recursive-descent expression evaluator ---------------------------------
//
// grammar:
//   expr       := add
//   add        := mul (('+' | '-') mul)*
//   mul        := atom (('*' | '/') atom)*
//   atom       := INT | IDENT | list | range_call | sum_call
//   list       := '[' ']' | '[' expr (',' expr)* ']' | '[' expr 'for' IDENT 'in' expr ']'
//   range_call := 'range' '(' expr ',' expr ')'
//   sum_call   := 'sum' '(' expr ')'

fn eval(text: String, env: Dict(Name, Value)) -> Result(Value, String) {
  use #(value, rest) <- then(eval_add(string.trim(text), env))
  case string.trim(rest) {
    "" -> Ok(value)
    leftover -> Error("unexpected trailing input: " <> leftover)
  }
}

fn then(
  result: Result(a, String),
  next: fn(a) -> Result(b, String),
) -> Result(b, String) {
  case result {
    Error(e) -> Error(e)
    Ok(v) -> next(v)
  }
}

fn eval_add(
  text: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  use #(left, rest) <- then(eval_mul(text, env))
  eval_add_loop(left, string.trim(rest), env)
}

fn eval_add_loop(
  left: Value,
  text: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  case starts_with_op(text, "+") {
    Ok(rest) -> {
      use #(right, rest2) <- then(eval_mul(string.trim(rest), env))
      use sum <- then(numeric_binop(left, right, fn(a, b) { a + b }))
      eval_add_loop(sum, string.trim(rest2), env)
    }
    Error(_) ->
      case starts_with_op(text, "-") {
        Ok(rest) -> {
          use #(right, rest2) <- then(eval_mul(string.trim(rest), env))
          use diff <- then(numeric_binop(left, right, fn(a, b) { a - b }))
          eval_add_loop(diff, string.trim(rest2), env)
        }
        Error(_) -> Ok(#(left, text))
      }
  }
}

fn eval_mul(
  text: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  use #(left, rest) <- then(eval_atom(text, env))
  eval_mul_loop(left, string.trim(rest), env)
}

fn eval_mul_loop(
  left: Value,
  text: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  case starts_with_op(text, "*") {
    Ok(rest) -> {
      use #(right, rest2) <- then(eval_atom(string.trim(rest), env))
      use product <- then(numeric_binop(left, right, fn(a, b) { a * b }))
      eval_mul_loop(product, string.trim(rest2), env)
    }
    Error(_) -> Ok(#(left, text))
  }
}

fn numeric_binop(
  left: Value,
  right: Value,
  op: fn(Int, Int) -> Int,
) -> Result(Value, String) {
  case left, right {
    VInt(a), VInt(b) -> Ok(VInt(op(a, b)))
    _, _ -> Error("expected two numbers")
  }
}

fn starts_with_op(text: String, op: String) -> Result(String, Nil) {
  case string.starts_with(text, op) {
    True -> Ok(string.drop_start(text, string.length(op)))
    False -> Error(Nil)
  }
}

fn eval_atom(
  text: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  let text = string.trim(text)
  case string.starts_with(text, "[") {
    True -> eval_list(string.drop_start(text, 1), env)
    False ->
      case starts_with_call(text, "range") {
        Ok(rest) -> eval_range(rest, env)
        Error(_) ->
          case starts_with_call(text, "sum") {
            Ok(rest) -> eval_sum(rest, env)
            Error(_) -> eval_int_or_ident(text, env)
          }
      }
  }
}

fn starts_with_call(text: String, name: String) -> Result(String, Nil) {
  case string.starts_with(text, name <> "(") {
    True -> Ok(string.drop_start(text, string.length(name) + 1))
    False -> Error(Nil)
  }
}

fn eval_range(
  after_paren: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  use #(lo, rest) <- then(eval_add(after_paren, env))
  case string.trim(rest) {
    "," <> rest2 -> {
      use #(hi, rest3) <- then(eval_add(rest2, env))
      case string.trim(rest3) {
        ")" <> rest4 ->
          case lo, hi {
            VInt(a), VInt(b) ->
              Ok(#(VList(int_range(a, b - 1) |> list.map(VInt)), rest4))
            _, _ -> Error("range() needs two integers")
          }
        other -> Error("expected ')' after range(..): " <> other)
      }
    }
    other -> Error("expected ',' in range(..): " <> other)
  }
}

fn eval_sum(
  after_paren: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  use #(value, rest) <- then(eval_add(after_paren, env))
  case string.trim(rest) {
    ")" <> rest2 ->
      case value {
        VList(items) ->
          case list.try_map(items, as_int) {
            Error(_) -> Error("sum() needs a list of integers")
            Ok(ints) ->
              Ok(#(VInt(list.fold(ints, 0, fn(a, b) { a + b })), rest2))
          }
        _ -> Error("sum() needs a list")
      }
    other -> Error("expected ')' after sum(..): " <> other)
  }
}

fn as_int(value: Value) -> Result(Int, Nil) {
  case value {
    VInt(n) -> Ok(n)
    _ -> Error(Nil)
  }
}

/// `[` has already been consumed. Handles `[]`, `[e, e, ...]` and
/// `[expr for ident in iterable]`. A comprehension is found by a raw split on
/// `" for "` before any evaluation, so the map expression can be re-evaluated once
/// per item with the loop variable bound differently each time.
fn eval_list(
  after_bracket: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  case string.trim(after_bracket) {
    "]" <> rest -> Ok(#(VList([]), rest))
    _ ->
      case find_top_level_for(after_bracket) {
        Ok(#(map_text, after_for)) ->
          eval_comprehension(map_text, after_for, env)
        Error(_) -> eval_list_literal(after_bracket, env)
      }
  }
}

/// Finds the first `" for "` that is not inside a nested `[` `]` or `(` `)`, and
/// splits there. Good enough for this prototype: comprehensions never nest.
fn find_top_level_for(text: String) -> Result(#(String, String), Nil) {
  find_top_level_for_loop(text, 0, "")
}

fn find_top_level_for_loop(
  text: String,
  depth: Int,
  acc: String,
) -> Result(#(String, String), Nil) {
  case depth == 0 && string.starts_with(text, " for ") {
    True -> Ok(#(acc, string.drop_start(text, 5)))
    False ->
      case string.pop_grapheme(text) {
        Error(_) -> Error(Nil)
        Ok(#(g, rest)) -> {
          let depth2 = case g {
            "[" | "(" -> depth + 1
            "]" | ")" -> depth - 1
            _ -> depth
          }
          find_top_level_for_loop(rest, depth2, acc <> g)
        }
      }
  }
}

fn eval_list_literal(
  text: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  use #(first, rest) <- then(eval_add(text, env))
  eval_list_rest([first], string.trim(rest), env)
}

fn eval_list_rest(
  acc: List(Value),
  text: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  case text {
    "]" <> rest -> Ok(#(VList(acc), rest))
    "," <> rest -> {
      use #(item, rest2) <- then(eval_add(rest, env))
      eval_list_rest(list.append(acc, [item]), string.trim(rest2), env)
    }
    other -> Error("expected ',' or ']' in list: " <> other)
  }
}

fn eval_comprehension(
  map_text: String,
  after_for: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  case string.split_once(after_for, " in ") {
    Error(_) -> Error("expected 'in' in comprehension")
    Ok(#(var_text, rest)) -> {
      let var_name = Name(string.trim(var_text))
      use #(iterable, rest2) <- then(eval_add(rest, env))
      case iterable {
        VList(items) -> {
          use mapped <- then(
            list.try_map(items, fn(item) {
              eval(map_text, dict.insert(env, var_name, item))
            }),
          )
          case string.trim(rest2) {
            "]" <> rest3 -> Ok(#(VList(mapped), rest3))
            other -> Error("expected ']' after comprehension: " <> other)
          }
        }
        _ -> Error("comprehension needs a list to iterate")
      }
    }
  }
}

fn eval_int_or_ident(
  text: String,
  env: Dict(Name, Value),
) -> Result(#(Value, String), String) {
  let digits = take_while(text, is_digit)
  case digits {
    "" -> {
      let ident = take_while(text, is_ident_char)
      case ident {
        "" -> Error("expected a value: " <> text)
        _ ->
          case dict.get(env, Name(ident)) {
            Ok(value) ->
              Ok(#(value, string.drop_start(text, string.length(ident))))
            Error(_) -> Error("name '" <> ident <> "' is not defined")
          }
      }
    }
    _ ->
      case int.parse(digits) {
        Ok(n) -> Ok(#(VInt(n), string.drop_start(text, string.length(digits))))
        Error(_) -> Error("bad integer: " <> digits)
      }
  }
}

fn take_while(text: String, pred: fn(String) -> Bool) -> String {
  case string.pop_grapheme(text) {
    Error(_) -> ""
    Ok(#(g, rest)) ->
      case pred(g) {
        True -> g <> take_while(rest, pred)
        False -> ""
      }
  }
}

fn is_digit(g: String) -> Bool {
  g == "0"
  || g == "1"
  || g == "2"
  || g == "3"
  || g == "4"
  || g == "5"
  || g == "6"
  || g == "7"
  || g == "8"
  || g == "9"
}

fn is_ident_char(g: String) -> Bool {
  is_digit(g)
  || string.contains("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_", g)
}

/// `[a, b]` inclusive, ascending; `[]` if `a > b`. (`gleam/list` has no `range`.)
fn int_range(a: Int, b: Int) -> List(Int) {
  case a > b {
    True -> []
    False -> [a, ..int_range(a + 1, b)]
  }
}
