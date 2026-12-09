///|
fn test_page(tools : String, more~ : String = "") -> String {
  "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"tools\":\{tools}\{more}}}"
}

///|
fn test_suite(list : String, cases : String) -> String {
  "{\"toolsList\":\{list},\"cases\":[\{cases}]}"
}

///|
fn fixture_error(source : String) -> String raise {
  try {
    ignore(audit(source))
    fail("expected invalid fixture")
  } catch {
    InvalidFixture(message) => message
    err => raise err
  }
}

///|
test "replays a tool declared on the final list page" {
  let first = test_page("[]", more=",\"nextCursor\":\"page-2\"")
  let last = test_page(
    "[{\"name\":\"lookup\",\"outputSchema\":{\"type\":\"object\"}}]",
  )
  let call = "{\"name\":\"look up\",\"tool\":\"lookup\",\"response\":{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"structuredContent\":{}}}}"
  assert_eq(audit(test_suite("[\{first},\{last}]", call))[0].status, "passed")
}

///|
test "rejects truncated, unordered, empty and looping tool lists" {
  let pending = test_page("[]", more=",\"nextCursor\":\"again\"")
  let complete = test_page("[]")
  for
    (list, message) in [
      (pending, "tools/list is incomplete because nextCursor is present"),
      ("[]", "tools/list needs at least one page"),
      (
        "[\{complete},\{complete}]",
        "nonfinal tools/list page requires a nonempty nextCursor",
      ),
      (
        "[\{pending},\{pending},\{complete}]",
        "tools/list repeated a pagination cursor",
      ),
    ] {
    assert_eq(fixture_error(test_suite(list, "{}")), message)
  }
}

///|
test "rejects duplicate tools across pages" {
  let tools = "[{\"name\":\"lookup\"}]"
  let first = test_page(tools, more=",\"nextCursor\":\"page-2\"")
  let last = test_page(tools)
  assert_eq(
    fixture_error(test_suite("[\{first},\{last}]", "{}")),
    "duplicate tool name lookup",
  )
}
