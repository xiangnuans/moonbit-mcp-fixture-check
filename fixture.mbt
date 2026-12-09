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
fn schema_index(list : Json) -> Map[String, @schema.Schema?] raise {
  let tools = result(list)
  if field(tools, "nextCursor") is Some(_) {
    raise InvalidFixture(
      "tools/list is incomplete because nextCursor is present",
    )
  }
  let index : Map[String, @schema.Schema?] = Map([])
  guard required(tools, "tools") is Array(entries) else {
    raise InvalidFixture("tools/list result must contain a tools array")
  }
  for tool in entries {
    let name = string_field(tool, "name")
    if index.contains(name) {
      raise InvalidFixture("duplicate tool name \{name}")
    }
    index[name] = match field(tool, "outputSchema") {
      Some(declaration) => Some(@schema.Schema::compile(declaration))
      None => None
    }
  }
  index
}

///|
fn check_response(
  name : String,
  response : Json,
  schema : @schema.Schema?,
) -> Array[Finding] raise {
  let value = result(response)
  match field(value, "isError") {
    Some(True) =>
      return [{ name, status: "skipped", detail: "tool-error result", }]
    Some(False) | None => ()
    Some(_) => raise InvalidFixture("isError must be a boolean")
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
pub fn audit(source : String) -> Array[Finding] raise {
  let document = @schema.parse(source)
  let tools = schema_index(required(document, "toolsList"))
  guard required(document, "cases") is Array(cases) && !cases.is_empty() else {
    raise InvalidFixture("cases must be a nonempty array")
  }
  let names : Map[String, Bool] = Map([])
  let findings : Array[Finding] = []
  for entry in cases {
    let name = string_field(entry, "name")
    if names.contains(name) {
      raise InvalidFixture("duplicate fixture name \{name}")
    }
    names[name] = true
    let tool = string_field(entry, "tool")
    match tools.get(tool) {
      Some(schema) =>
        findings.append(
          check_response(name, required(entry, "response"), schema),
        )
      None =>
        findings.push({
          name,
          status: "failed",
          detail: "tool absent from tools/list",
        })
    }
  }
  findings
}
