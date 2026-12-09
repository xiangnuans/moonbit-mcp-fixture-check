///|
pub(all) struct Finding {
  name : String
  status : String
  detail : String
}

///|
pub suberror FixtureError {
  InvalidFixture(String)
}

///|
fn field(document : Json, name : String) -> Json? {
  match document {
    Object(values) => values.get(name)
    _ => None
  }
}

///|
fn required(document : Json, name : String) -> Json raise FixtureError {
  match field(document, name) {
    Some(value) => value
    None => raise InvalidFixture("missing field \{name}")
  }
}

///|
fn string_field(document : Json, name : String) -> String raise FixtureError {
  match required(document, name) {
    String(value) if value != "" => value
    _ => raise InvalidFixture("expected a nonempty string for \{name}")
  }
}

///|
fn correlation_id(message : Json) -> Json raise FixtureError {
  match field(message, "id") {
    Some(String(_) as id) => id
    Some(Number(number, ..) as id) if number == number.trunc() &&
      number >= -9007199254740991.0 &&
      number <= 9007199254740991.0 => id
    _ => raise InvalidFixture("expected a string or safe integer JSON-RPC id")
  }
}

///|
fn correlate(
  request : Json,
  response : Json,
  tool : String,
) -> Unit raise FixtureError {
  guard field(request, "jsonrpc") == Some(Json::string("2.0")) &&
    field(request, "method") == Some(Json::string("tools/call")) &&
    field(request, "result") is None &&
    field(request, "error") is None else {
    raise InvalidFixture("expected a JSON-RPC tools/call request")
  }
  let params = required(request, "params")
  guard string_field(params, "name") == tool else {
    raise InvalidFixture("request tool name does not match fixture tool")
  }
  guard correlation_id(request) == correlation_id(response) else {
    raise InvalidFixture("request id does not match response id")
  }
}

///|
fn result(message : Json) -> Json raise FixtureError {
  guard field(message, "jsonrpc") == Some(Json::string("2.0")) &&
    field(message, "id") is Some(_) &&
    field(message, "error") is None else {
    raise InvalidFixture("expected a successful JSON-RPC 2.0 response envelope")
  }
  match required(message, "result") {
    Object(_) as value => value
    _ => raise InvalidFixture("JSON-RPC result must be an object")
  }
}

///|
fn listed_tools(list : Json) -> Array[Json] raise FixtureError {
  let pages = match list {
    Array(pages) => pages
    _ => [list]
  }
  guard !pages.is_empty() else {
    raise InvalidFixture("tools/list needs at least one page")
  }
  let cursors : Map[String, Bool] = Map([])
  let entries = []
  for index, message in pages {
    let page = result(message)
    let last = index + 1 == pages.length()
    match (last, field(page, "nextCursor")) {
      (true, None) => ()
      (false, Some(String(cursor))) if cursor != "" => {
        if cursors.contains(cursor) {
          raise InvalidFixture("tools/list repeated a pagination cursor")
        }
        cursors[cursor] = true
      }
      (true, _) =>
        raise InvalidFixture(
          "tools/list is incomplete because nextCursor is present",
        )
      (false, _) =>
        raise InvalidFixture(
          "nonfinal tools/list page requires a nonempty nextCursor",
        )
    }
    guard required(page, "tools") is Array(tools) else {
      raise InvalidFixture("tools/list result must contain a tools array")
    }
    entries.append(tools)
  }
  entries
}

///|
priv struct ToolSchemas {
  input : @schema.Schema?
  output : @schema.Schema?
}

///|
fn optional_schema(tool : Json, key : String) -> @schema.Schema? raise {
  match field(tool, key) {
    Some(declaration) => Some(@schema.Schema::compile(declaration))
    None => None
  }
}

///|
fn schema_index(list : Json) -> Map[String, ToolSchemas] raise {
  let entries = listed_tools(list)
  let index : Map[String, ToolSchemas] = Map([])
  for tool in entries {
    let name = string_field(tool, "name")
    if index.contains(name) {
      raise InvalidFixture("duplicate tool name \{name}")
    }
    index[name] = {
      input: optional_schema(tool, "inputSchema"),
      output: optional_schema(tool, "outputSchema"),
    }
  }
  index
}

///|
fn check_arguments(
  name : String,
  request : Json,
  input_schema : @schema.Schema?,
) -> Array[Finding] raise {
  let params = required(request, "params")
  let arguments = match field(params, "arguments") {
    None => Json::empty_object()
    Some(Object(_) as value) => value
    Some(_) => raise InvalidFixture("request arguments must be a JSON object")
  }
  guard input_schema is Some(compiled) else { return [] }
  compiled
  .faults(arguments)
  .map(fault => {
    let path = if fault.instance_path == "" { "/" } else { fault.instance_path }
    {
      name,
      status: "failed",
      detail: "input \{path} violates \{fault.keyword}",
    }
  })
}

///|
priv enum ExpectedResult {
  Output
  ToolError
  RpcError(Int32)
}

///|
fn error_code(code : Json) -> Int32 raise FixtureError {
  match code {
    Number(value, ..) if value == value.trunc() &&
      value >= -2147483648.0 &&
      value <= 2147483647.0 => value.to_int()
    _ => raise InvalidFixture("expected a signed 32-bit JSON-RPC error code")
  }
}

///|
fn expectation(entry : Json) -> ExpectedResult raise FixtureError {
  match (field(entry, "expect"), field(entry, "errorCode")) {
    (None, None) => Output
    (Some(String("tool-error")), None) => ToolError
    (Some(String("rpc-error")), Some(code)) => RpcError(error_code(code))
    _ =>
      raise InvalidFixture(
        "use expect: tool-error or expect: rpc-error with errorCode",
      )
  }
}

///|
fn check_response(
  name : String,
  response : Json,
  schema : @schema.Schema?,
  expected : ExpectedResult,
) -> Array[Finding] raise {
  if field(response, "error") is Some(error) {
    guard field(response, "jsonrpc") == Some(Json::string("2.0")) &&
      field(response, "id") is Some(_) &&
      field(response, "result") is None &&
      field(error, "message") is Some(String(_)) else {
      raise InvalidFixture("expected a valid JSON-RPC error response")
    }
    let code = error_code(required(error, "code"))
    return match expected {
      RpcError(wanted) if code == wanted =>
        [{ name, status: "passed", detail: "expected JSON-RPC error \{code}", }]
      RpcError(wanted) =>
        [
          {
            name,
            status: "failed",
            detail: "expected JSON-RPC error \{wanted}, received \{code}",
          },
        ]
      _ =>
        [
          {
            name,
            status: "failed",
            detail: "unexpected JSON-RPC error \{code}",
          },
        ]
    }
  }
  let value = result(response)
  let is_error = match field(value, "isError") {
    Some(True) => true
    Some(False) | None => false
    Some(_) => raise InvalidFixture("isError must be a boolean")
  }
  match expected {
    ToolError if is_error =>
      return [{ name, status: "passed", detail: "expected tool error", }]
    ToolError =>
      return [
        {
          name,
          status: "failed",
          detail: "expected tool error but received success",
        },
      ]
    RpcError(code) =>
      return [
        {
          name,
          status: "failed",
          detail: "expected JSON-RPC error \{code}, received result",
        },
      ]
    Output if is_error =>
      return [{ name, status: "skipped", detail: "tool-error result", }]
    Output => ()
  }
  guard schema is Some(compiled) else {
    return [{ name, status: "skipped", detail: "tool has no outputSchema", }]
  }
  guard field(value, "structuredContent") is Some(content) else {
    return [{ name, status: "failed", detail: "missing structuredContent", }]
  }
  let faults = compiled.faults(content)
  if faults.is_empty() {
    return [{ name, status: "passed", detail: "output matches its schema", }]
  }
  faults.map(fault => {
    let path = if fault.instance_path == "" { "/" } else { fault.instance_path }
    { name, status: "failed", detail: "\{path} violates \{fault.keyword}", }
  })
}

///|
pub fn audit(
  source : String,
  require_coverage~ : Bool = false,
  tools_list? : String,
) -> Array[Finding] raise {
  let document = @schema.parse(source)
  let listing = match tools_list {
    Some(candidate) => @schema.parse(candidate)
    None => required(document, "toolsList")
  }
  let tools = schema_index(listing)
  guard required(document, "cases") is Array(cases) && !cases.is_empty() else {
    raise InvalidFixture("cases must be a nonempty array")
  }
  let names : Map[String, Bool] = Map([])
  let covered : Map[String, Bool] = Map([])
  let findings : Array[Finding] = []
  for entry in cases {
    let name = string_field(entry, "name")
    if names.contains(name) {
      raise InvalidFixture("duplicate fixture name \{name}")
    }
    names[name] = true
    let tool = string_field(entry, "tool")
    match tools.get(tool) {
      Some(schemas) => {
        let response = required(entry, "response")
        let mut input_valid = true
        if field(entry, "request") is Some(request) {
          correlate(request, response, tool)
          let errors = check_arguments(name, request, schemas.input)
          input_valid = errors.is_empty()
          findings.append(errors)
        }
        let expected = expectation(entry)
        let checked = check_response(name, response, schemas.output, expected)
        if require_coverage &&
          input_valid &&
          expected is Output &&
          checked[0].status == "passed" {
          covered[tool] = true
        }
        findings.append(checked)
      }
      None =>
        findings.push({
          name,
          status: "failed",
          detail: "tool absent from tools/list",
        })
    }
  }
  if require_coverage {
    let missing = []
    for tool, schemas in tools {
      if schemas.output is Some(_) && !covered.contains(tool) {
        missing.push(tool)
      }
    }
    missing.sort_by(String::lexical_compare)
    for tool in missing {
      findings.push({
        name: tool,
        status: "failed",
        detail: "no passing fixture covers this output schema",
      })
    }
  }
  findings
}
