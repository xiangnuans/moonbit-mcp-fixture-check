///|
fn main {
  let args = @env.args()
  if args.length() != 2 {
    println("Usage: mcp-fixture-check FIXTURES.json")
    @env.exit(2)
  }
  let findings = @fixture.audit(@fs.read_file_to_string(args[1])) catch {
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
