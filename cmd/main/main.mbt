///|
priv struct Options {
  file : String
  require_coverage : Bool
}

///|
fn parse_args(args : Array[String]) -> Options? {
  let files = []
  let mut require_coverage = false
  for arg in args[1:] {
    if arg == "--require-coverage" {
      require_coverage = true
    } else if arg.has_prefix("--") {
      return None
    } else {
      files.push(arg)
    }
  }
  if files.length() != 1 {
    return None
  }
  Some({ file: files[0], require_coverage, })
}

///|
fn main {
  guard parse_args(@env.args()) is Some(options) else {
    println("Usage: mcp-fixture-check [--require-coverage] FIXTURES.json")
    @env.exit(2)
  }
  let findings = @fixture.audit(
    @fs.read_file_to_string(options.file),
    require_coverage=options.require_coverage,
  ) catch {
    @fixture.InvalidFixture(message) => {
      println("Cannot check fixtures: \{message}")
      @env.exit(2)
    }
    err => {
      println("Cannot check fixtures: \{err}")
      @env.exit(2)
    }
  }
  let mut failed = false
  let mut checked = false
  for item in findings {
    println("\{item.status} \{item.name} · \{item.detail}")
    if item.status == "failed" {
      failed = true
    }
    if item.status == "passed" {
      checked = true
    }
  }
  if failed {
    @env.exit(1)
  }
  if !checked {
    println("No successful tool output with a declared schema was checked.")
    @env.exit(2)
  }
}
