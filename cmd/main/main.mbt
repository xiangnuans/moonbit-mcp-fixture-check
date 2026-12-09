///|
priv struct Options {
  file : String
  require_coverage : Bool
  json : Bool
}

///|
fn parse_args(args : Array[String]) -> Options? {
  let files = []
  let mut require_coverage = false
  let mut json = false
  for arg in args[1:] {
    if arg == "--require-coverage" {
      require_coverage = true
    } else if arg == "--json" {
      json = true
    } else if arg.has_prefix("--") {
      return None
    } else {
      files.push(arg)
    }
  }
  if files.length() != 1 {
    return None
  }
  Some({ file: files[0], require_coverage, json, })
}

///|
priv struct Report {
  input : String
  findings : Array[@fixture.Finding]
  error : String?
}

///|
fn audit_file(input : String, require_coverage : Bool) -> Report {
  try @fixture.audit(@fs.read_file_to_string(input), require_coverage~) catch {
    @fixture.InvalidFixture(message) =>
      { input, findings: [], error: Some(message), }
    err => { input, findings: [], error: Some("\{err}"), }
  } noraise {
    findings => { input, findings, error: None, }
  }
}

///|
fn Report::exit_code(self : Report) -> Int32 {
  if self.error is Some(_) {
    return 2
  }
  let mut checked = false
  for item in self.findings {
    if item.status == "failed" {
      return 1
    }
    if item.status == "passed" {
      checked = true
    }
  }
  if checked {
    0
  } else {
    2
  }
}

///|
fn Report::json_value(self : Report) -> Json {
  let items = self.findings.map(item => {
    Json::object({
      "name": Json::string(item.name),
      "status": Json::string(item.status),
      "detail": Json::string(item.detail),
    })
  })
  Json::object({
    "input": Json::string(self.input),
    "exitCode": Json::number(self.exit_code().to_double()),
    "findings": Json::array(items),
    "error": match self.error {
      Some(message) => Json::string(message)
      None => Json::null()
    },
  })
}

///|
fn Report::print_text(self : Report) -> Unit {
  if self.error is Some(message) {
    println("Cannot check fixtures: \{message}")
    return
  }
  for item in self.findings {
    println("\{item.status} \{item.name} · \{item.detail}")
  }
  if self.exit_code() == 2 {
    println("No successful tool output with a declared schema was checked.")
  }
}

///|
fn main {
  guard parse_args(@env.args()) is Some(options) else {
    println(
      "Usage: mcp-fixture-check [--require-coverage] [--json] FIXTURES.json",
    )
    @env.exit(2)
  }
  let report = audit_file(options.file, options.require_coverage)
  if options.json {
    println(report.json_value().stringify())
  } else {
    report.print_text()
  }
  @env.exit(report.exit_code())
}
