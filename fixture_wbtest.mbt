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

///|
fn test_case(name : String, response : String, extra~ : String = "") -> String {
  "{\"name\":\"\{name}\",\"tool\":\"lookup\",\"response\":\{response}\{extra}}"
}

///|
test "checks expected MCP tool errors and JSON-RPC errors separately" {
  let list = test_page("[{\"name\":\"lookup\"}]")
  let tool_error = "{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"isError\":true}}"
  let rpc_error = "{\"jsonrpc\":\"2.0\",\"id\":2,\"error\":{\"code\":-32602,\"message\":\"Invalid params\"}}"
  let matching = [
    test_case("tool", tool_error, extra=",\"expect\":\"tool-error\""),
    test_case(
      "rpc",
      rpc_error,
      extra=",\"expect\":\"rpc-error\",\"errorCode\":-32602",
    ),
  ]
  for entry in matching {
    assert_eq(audit(test_suite(list, entry))[0].status, "passed")
  }
  for
    entry in [
      test_case(
        "wrong code",
        rpc_error,
        extra=",\"expect\":\"rpc-error\",\"errorCode\":-32601",
      ),
      test_case(
        "wrong error layer",
        tool_error,
        extra=",\"expect\":\"rpc-error\",\"errorCode\":-32602",
      ),
      test_case("unexpected", rpc_error),
      test_case(
        "success when error expected",
        "{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{}}",
        extra=",\"expect\":\"tool-error\"",
      ),
    ] {
    assert_eq(audit(test_suite(list, entry))[0].status, "failed")
  }
}

///|
test "rejects malformed or ambiguous JSON-RPC errors" {
  let list = test_page("[{\"name\":\"lookup\"}]")
  for
    response in [
      "{\"jsonrpc\":\"2.0\",\"id\":2,\"error\":{\"code\":-1}}", "{\"jsonrpc\":\"2.0\",\"id\":2,\"error\":{\"code\":-1.5,\"message\":\"Error\"}}",
      "{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{},\"error\":{\"code\":-1,\"message\":\"Error\"}}",
    ] {
    assert_true(
      fixture_error(test_suite(list, test_case("bad error", response))).contains(
        "JSON-RPC",
      ),
    )
  }
}
