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

///|
fn test_request(
  id : String,
  tool~ : String = "lookup",
  args~ : String = "",
) -> String {
  ",\"request\":{\"jsonrpc\":\"2.0\",\"id\":\{id},\"method\":\"tools/call\",\"params\":{\"name\":\"\{tool}\"\{args}}}"
}

///|
test "pairs string and numeric request ids without coercion" {
  let list = test_page(
    "[{\"name\":\"lookup\",\"outputSchema\":{\"type\":\"object\"}}]",
  )
  for id in ["12", "\"call-δ\""] {
    let response = "{\"jsonrpc\":\"2.0\",\"id\":\{id},\"result\":{\"structuredContent\":{}}}"
    assert_eq(
      audit(
        test_suite(list, test_case("pair", response, extra=test_request(id))),
      )[0].status,
      "passed",
    )
  }
  let response = "{\"jsonrpc\":\"2.0\",\"id\":12,\"result\":{\"structuredContent\":{}}}"
  let entry = test_case(
    "unrelated result",
    response,
    extra=test_request("\"12\""),
  )
  assert_eq(
    fixture_error(test_suite(list, entry)),
    "request id does not match response id",
  )
}

///|
test "rejects mismatched tools, null ids and unsafe numeric ids in a pair" {
  let list = test_page("[{\"name\":\"lookup\"}]")
  let response = "{\"jsonrpc\":\"2.0\",\"id\":12,\"result\":{}}"
  let unlinked = test_case(
    "wrong tool",
    response,
    extra=test_request("12", tool="another"),
  )
  assert_eq(
    fixture_error(test_suite(list, unlinked)),
    "request tool name does not match fixture tool",
  )
  for id in ["null", "12.5", "9007199254740992"] {
    let invalid = test_case("invalid id", response, extra=test_request(id))
    assert_eq(
      fixture_error(test_suite(list, invalid)),
      "expected a string or safe integer JSON-RPC id",
    )
  }
}

///|
test "checks request arguments against the declared input schema" {
  let list = test_page(
    "[{\"name\":\"lookup\",\"inputSchema\":{\"type\":\"object\",\"required\":[\"sku\"],\"properties\":{\"sku\":{\"type\":\"string\"}}},\"outputSchema\":{\"type\":\"object\"}}]",
  )
  let response = "{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"structuredContent\":{}}}"
  let good = test_case(
    "valid sku",
    response,
    extra=test_request("2", args=",\"arguments\":{\"sku\":\"book\"}"),
  )
  assert_eq(audit(test_suite(list, good))[0].status, "passed")
  let bad = test_case(
    "numeric sku",
    response,
    extra=test_request("2", args=",\"arguments\":{\"sku\":5}"),
  )
  let checked = audit(test_suite(list, bad))
  assert_eq(checked[0].detail, "input /sku violates type")
  assert_eq(checked[1].status, "passed")
  let omitted = test_case("missing sku", response, extra=test_request("2"))
  assert_eq(
    audit(test_suite(list, omitted))[0].detail,
    "input / violates required",
  )
}

///|
test "rejects non-object tool arguments even without an input schema" {
  let list = test_page("[{\"name\":\"lookup\"}]")
  let response = "{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{}}"
  let bad = test_case(
    "array arguments",
    response,
    extra=test_request("2", args=",\"arguments\":[]"),
  )
  assert_eq(
    fixture_error(test_suite(list, bad)),
    "request arguments must be a JSON object",
  )
}

///|
test "coverage requires a passing normal response for each output schema" {
  let list = test_page(
    "[{\"name\":\"z-last\",\"outputSchema\":{\"type\":\"object\"}},{\"name\":\"lookup\",\"outputSchema\":{\"type\":\"object\"}},{\"name\":\"x-plain\"},{\"name\":\"a-first\",\"outputSchema\":{\"type\":\"object\"}}]",
  )
  let error = "{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"isError\":true}}"
  let negative = test_case(
    "expected error",
    error,
    extra=",\"expect\":\"tool-error\"",
  )
  let normal = test_case(
    "regular response", "{\"jsonrpc\":\"2.0\",\"id\":3,\"result\":{\"structuredContent\":{}}}",
  )
  let results = audit(
    test_suite(list, "\{negative},\{normal}"),
    require_coverage=true,
  )
  assert_eq(results.length(), 4)
  assert_eq(results[2].name, "a-first")
  assert_eq(results[3].name, "z-last")
  assert_eq(results[3].detail, "no passing fixture covers this output schema")
  let error_only = audit(test_suite(list, negative), require_coverage=true)
  assert_eq(error_only[2].name, "lookup")
}

///|
test "invalid input blocks coverage even when the response validates" {
  let list = test_page(
    "[{\"name\":\"lookup\",\"inputSchema\":{\"type\":\"object\",\"required\":[\"sku\"]},\"outputSchema\":{\"type\":\"object\"}}]",
  )
  let normal = test_case(
    "missing request argument",
    "{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"structuredContent\":{}}}",
    extra=test_request("2"),
  )
  let results = audit(test_suite(list, normal), require_coverage=true)
  assert_eq(results[0].status, "failed")
  assert_eq(results[1].status, "passed")
  assert_eq(results[2].detail, "no passing fixture covers this output schema")
}

///|
test "replays captured output against a candidate tool listing" {
  let old = test_page(
    "[{\"name\":\"lookup\",\"outputSchema\":{\"type\":\"object\",\"properties\":{\"quantity\":{\"type\":\"integer\"}}}}]",
  )
  let candidate = test_page(
    "[{\"name\":\"lookup\",\"outputSchema\":{\"type\":\"object\",\"properties\":{\"quantity\":{\"type\":\"string\"}}}}]",
  )
  let call = test_case(
    "replay", "{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"structuredContent\":{\"quantity\":3}}}",
  )
  let suite = test_suite(old, call)
  assert_eq(audit(suite)[0].status, "passed")
  let replay = audit(suite, tools_list=candidate)
  assert_eq(replay[0].status, "failed")
  assert_eq(replay[0].detail, "/quantity violates type")
}
