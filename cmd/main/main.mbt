///|
priv struct Options {
  files : Array[String]
  require_coverage : Bool
  json : Bool
  candidate : String?
}

///|
fn parse_args(args : Array[String]) -> Options? {
  let files = []
  let mut require_coverage = false
  let mut json = false
  let mut candidate = None
  let mut parse_options = true
  for arg in args[1:] {
    if !parse_options {
      files.push(arg)
    } else if arg == "--" {
      parse_options = false
    } else if arg == "--require-coverage" {
      require_coverage = true
    } else if arg == "--json" {
      json = true
    } else if arg.strip_prefix("--tools-list=") is Some(path) {
      if path.is_empty() || candidate is Some(_) {
        return None
      }
      candidate = Some(path.to_owned())
    } else if arg.has_prefix("--") {
      return None
    } else {
      files.push(arg)
    }
  }
  if files.is_empty() {
    return None
  }
  Some({ files, require_coverage, json, candidate, })
}

///|
priv struct Report {
  input : String
  findings : Array[@fixture.Finding]
  error : String?
  candidate : String?
}

///|
fn read_candidate(path : String?) -> Result[String?, String] {
  guard path is Some(file) else { return Ok(None) }
  try @fs.read_file_to_string(file) catch {
    err => Err("cannot read tools list \{file}: \{Repr(err)}")
  } noraise {
    source => Ok(Some(source))
  }
}

///|
fn audit_file(
  input : String,
  options : Options,
  candidate_source : Result[String?, String],
) -> Report {
  let candidate = options.candidate
  let tools_list = match candidate_source {
    Ok(source) => source
    Err(message) =>
      return { input, findings: [], error: Some(message), candidate, }
  }
  try
    @fixture.audit(
      @fs.read_file_to_string(input),
      require_coverage=options.require_coverage,
      tools_list?,
    )
  catch {
    @fixture.InvalidFixture(message) =>
      { input, findings: [], error: Some(message), candidate, }
    err => { input, findings: [], error: Some("\{err}"), candidate, }
  } noraise {
    findings => { input, findings, error: None, candidate, }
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
    "toolsListOverride": match self.candidate {
      Some(path) => Json::string(path)
      None => Json::null()
    },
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
      "Usage: mcp-fixture-check [--require-coverage] [--json] [--tools-list=LISTING.json] FIXTURES.json [MORE.json ...]",
    )
    @env.exit(2)
  }
  let reports = []
  let mut exit_code = 0
  let candidate = read_candidate(options.candidate)
  for file in options.files {
    let report = audit_file(file, options, candidate)
    let code = report.exit_code()
    if code > exit_code {
      exit_code = code
    }
    reports.push(report)
  }
  if options.json {
    let json = if reports.length() == 1 {
      reports[0].json_value()
    } else {
      Json::object({
        "exitCode": Json::number(exit_code.to_double()),
        "reports": Json::array(reports.map(Report::json_value)),
      })
    }
    println(json.stringify())
  } else {
    for report in reports {
      if reports.length() > 1 {
        println("== \{report.input} ==")
      }
      report.print_text()
    }
  }
  @env.exit(exit_code)
}
