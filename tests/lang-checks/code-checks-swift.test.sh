#!/usr/bin/env bash
# code-checks.mjs literals for Swift, a scanner without Swift tools: comments, every kind of string, interpolation,
# regex literals against division, numbers against names that hold digits, and what may stand in place.
# Fixtures are heredocs; a line that must be reported carries the mark of lib/code-checks.sh.
# reads: kit/templates/project/lint
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/../code-checks/lib/code-checks.sh"

new_repo comments
source_file comments.swift <<'SWIFT'
#!/usr/bin/env swift
// show("no") 42
/* show("no") 42 */
/* outer /* inner "q */ still a comment 42 "x" */
/* a
   /* b
   */
   show("still a comment") 7
*/
/// doc "x" 42
/** doc block 42 */
func c(a: Int, b: Int) {
  show(1) // 42 "x"
  /* " */ show(42) //~
  show(a /* 42 */, b)
  show(42 /* "x" */) //~
  /* /* /* */ */ */ show("after") //~
  show(a) /* opens "
  here and ends */ show(43) //~
  show(a) // /* this opens nothing
  show(44) //~
}
SWIFT
stage
run
marked "comments" comments.swift

new_repo strings
source_file strings.swift <<'SWIFT'
func strings(a: Int, b: Int) {
  show("plain") //~
  show("")
  show("a\"b") //~
  show("\\") //~
  show("\n") //~
  show("\u{1F600}") //~
  show("http://example.test") //~
  show("/* not a comment") //~
  show("*/") //~
  show("two", "of them") //~~
  show(42) //~
  show(#""#)
  show(#"a"b"#) //~
  show(#"ends in a backslash \"#) //~
  show(##"a"#b"##) //~
  show(43) //~
  show(/*~*/ """
    she said "so" and ""
    """)
  show(/*~*/ """
    escaped \""" quotes
    """)
  show(/*~*/ #"""
    she said """ here
    """#)
  show("""
    """)
  show("""
    \(a)
    """)
  show("""
    \(a)\
    \(b)
    """)
  show(/*~*/ """
    \(a)
    \(b)
    """)
  show(/*~*/ """
    // " /* {
    """)
  show(44) //~
}
SWIFT
source_file interpolation.swift <<'SWIFT'
func interpolation(a: Int, b: Int, xs: [Int], dict: [String: String]) {
  show("\(a)")
  show("\(a)\(b)")
  show("\(a):\(b)") //~
  show("\(a) items") //~
  show("\(foo("x"))") //~
  show("x \(foo("y"))") //~~
  show("\(max(a, (b + 2)))") //~
  show("\(dict["k"]!)") //~
  show("\(f(")"))") //~
  show("\(f("("))") //~
  show("\(a /* ) " */)")
  show("\(xs.map { $0 })")
  show("\("\(a)")")
  show("\("\(g("deep"))")") //~
  show(#"\#(a)"#)
  show(#"\(a)"#) //~
  show(#"\#(a) of \#(b)"#) //~
  show(##"\##(a)"##)
  show(##"\#(a)"##) //~
  show("\(a, specifier: "%.2f")") //~
  show("\\(a)") //~
  show("""
    \(foo(/*~*/ "inside"))
    """)
  show(42) //~
}
SWIFT
stage
run
marked "strings and interpolation" strings.swift interpolation.swift

new_repo regex
source_file regex.swift <<'SWIFT'
func regex(a: Int, b: Int, total: Int, count: Int, values: [Int], name: String, maybe: Int?) {
  show(a / b)
  show(a/b)
  show(a / b / count)
  show((a) / (b))
  show(values[0] / count)
  show(maybe! / count)
  show(total.bitWidth / count)
  show(-total / count)
  show(a / 2) //~
  show(2 / a) //~
  var x = total
  x /= count
  x /= 2 //~
  let y = total
    / count
  show(values.reduce(1, /))
  show(values.sorted(by: >))
  show(/ab+c/) //~
  show(#/a/b/#) //~
  show(/[a-z\/]+/) //~
  show(name.split(separator: /,\s*/)) //~
  show(/"/) //~
  show(/\/\//) //~
  show(#/ "// /* /#) //~
  show(/[)}\]]+/) //~
  show(/x{2}\(/) //~
  let pattern = /x+/ //~
  if name.contains(/\d+/) { show(a) } //~
  show(/*~*/ #/
    a+   # a comment in a regex "
    )
    /#)
  show(a, /y/) //~
  show([/z/]) //~
  show(a == b ? /yes/ : nil) //~
  show(42) //~
}
func word() -> Regex<Substring> { return /abc/ } //~
struct Vec {
  static func / (l: Vec, r: Vec) -> Vec { l }
  static func /= (l: inout Vec, r: Vec) {}
}
SWIFT
stage
run
marked "regex literals and division" regex.swift

new_repo numbers
source_file numbers.swift <<'SWIFT'
func numbers(x: Int, arr: [Int], pair: (Int, Int, Int), nested: ((Int, Int), Int)) {
  f(0x1F) //~
  f(0b1010) //~
  f(0o17) //~
  f(3.14) //~
  f(1e5) //~
  f(1.5e-3) //~
  f(0x1p4) //~
  f(1_000) //~
  f(-5) //~
  f(x-5) //~
  f(x*2) //~
  x += 2 //~
  f(arr[2]) //~
  f(0..<5) //~
  f(0...9) //~
  f(x ?? 30) //~
  view.padding(16) //~
  f(CGFloat(8), CGFloat(9)) //~~
  f(2.5, 10.0) //~~
  f(0, 1, -1, 0.0, 1.0)
  f(x - 1, x + 1, 1..<x)
  f(arr.map { $0 + $1 })
  f(pair.0, pair.1, pair.2)
  f(nested.0.1)
  f(Int64(x), x2, _3, Base64.self, utf8, SHA256.self, value.v2)
  f(`default`, `class`)
  f(\.self, \Foo.bar2, #file, #line, #selector(Foo.baz2))
  f(nil, true, false)
}
func `adds 2 numbers to "nothing"`() {}
SWIFT
stage
run
marked "numbers and names with digits" numbers.swift

new_repo allowed
source_file allowed.swift <<'SWIFT'
let width = 320
private let key = "storage.key"
public let sizes = [2, 4, 8]
let (low, high) = (10, 20)
let total = width
    + 30
let made = make(kind: "x")
    .padded(4)
let table = [
  "a": 5,
  "b": 6,
]
#if DEBUG
let level = 7
#endif
var count = 5 //~
let built = [2].map { $0 * 3 } //~
let formatter: Formatter = {
  let f = Formatter()
  f.format = "yyyy" //~
  return f
}()
send(42) //~
if let v = load(5) { use(v) } //~
struct S {
  static let a = 2
  private static let timeout: TimeInterval = 30
  public static let names = ["a", "b"]
  static let first = 2, second = 3
  static let url = URL(string: "https://example.test")!
  static let ratio: Double = 3.14
  static let pattern = /a+/
  static let multi = """
    some text
    """
  static let wrapped = Wrapper(
    size: 44,
    label: "x"
  )
  let inset = 8 //~
  var b = 3 //~
  static var c = 4 //~
  static let d = 5; var e = 6 //~
  static let closure = { send(9) } //~
  static let thing = Thing(action: { send("go") }, size: 12) //~
  func g(x: Int = 25) { //~
    let local = 26 //~
    guard let y = load("name") else { return } //~
  }
  static func h() -> Int { 27 } //~
}
extension S {
  static let extra = 28
}
SWIFT
source_file named.swift <<'SWIFT'
let n10 = 10 //~
let ten = 10 //~
enum K {
  static let port8080 = 8080 //~
  static let maxRetries = 3
  static let http2Port = 8443
  static let sha256Size = 32
  static let open = "open"
}
SWIFT
source_file enums.swift <<'SWIFT'
enum Name: String {
  case alpha = "a", beta = "b"
  case gamma = "g"
  case delta
}
enum Code: Int { case ok = 200, missing = 404 }
indirect enum Tree: Int {
  case leaf = 7
  func label() -> String {
    switch self {
    case .leaf: return "leaf" //~
    }
  }
  static let limit = 12
  var size: Int { 13 } //~
}
struct Outer {
  enum Inner: String { case x = "x-raw" }
  let y = 14 //~
}
func s(v: String, n: Int, o: Int?) {
  switch v {
  case "a": break //~
  case "b", "c": break //~~
  default: break
  }
  switch n {
  case 5: break //~
  default: break
  }
  if case 6 = n {} //~
  switch o {
  case .some(let x) where x > 7: break //~
  default: break
  }
}
enum Assoc { case sized(Int = 9) } //~
SWIFT
source_file attributes.swift <<'SWIFT'
import Testing

@available(iOS 17.0, macOS 14, *)
struct A {}
@available(*, deprecated, message: "use B instead")
func old() {}
@available(swift, introduced: 5.9)
func newer() {}
@objc(legacyName:)
func legacy(_ x: Int) {}
func g() {
  if #available(iOS 17.4, *) {}
  if #unavailable(iOS 16.4) {}
  guard #available(watchOS 10, *) else { return }
}
@Test("adds two numbers") func add() {}
@Suite("Math") struct M {}
@Test("rows", arguments: [2, 3]) func rows(n: Int) {} //~~
@Test(
  "spread over lines",
  .bug("https://example.test/7"), //~
  .timeLimit(.minutes(5)) //~
)
func spread() {}
@Test(arguments: ["a"]) func bare(v: String) {} //~
@Test(.disabled("flaky")) func off() {} //~
@Suite(.bug(id: 42)) struct N {} //~
@AppStorage("username") var user = "" //~
func h() {
  #warning("to do") //~
}
SWIFT
source_file i18n.swift <<'SWIFT'
func texts(id: Int) {
  show(String(localized: "save.button"))
  show(String(localized: "save_button"))
  show(NSLocalizedString("menu.title", comment: ""))
  show(String(localized: "Save changes")) //~
  show(NSLocalizedString("Save changes", comment: "")) //~
  show(NSLocalizedString("menu.close", comment: "Closes")) //~
  show(String(localized: "menu.open", comment: "Opens it")) //~
  show(String(localized: "menu.more", defaultValue: "More")) //~
  show(String(localized: "row.\(id)")) //~
  Text("Save") //~
  Text("save.button") //~
  Button("OK") {} //~
  Label("Title", systemImage: "star") //~~
}
SWIFT
stage
run
marked "what may stand in place" allowed.swift named.swift enums.swift attributes.swift i18n.swift

new_repo text
source_file a.swift <<'SWIFT'
func f() {
  show("two words")
  show(",") //~
  show(42) //~
}
SWIFT
settings '{"code_checks":{"literals":{"text":false}}}'
stage
run
marked "text false" a.swift

# line endings, a byte order mark and an excluded file
new_repo bytes
source_file crlf.swift <<'SWIFT'
// a comment
func f() {
  show("""
    """)
  show(42) //~
}
SWIFT
sed -i 's/$/\r/' "$R/crlf.swift"
printf '\357\273\277' >"$R/bom.swift"
cat >>"$R/bom.swift" <<'SWIFT'
let a = 30
SWIFT
source_file gen/x.swift <<'SWIFT'
show("excluded
SWIFT
settings '{"code_checks":{"literals":{"exclude":["gen/**"]}}}'
stage
run
marked "CRLF, BOM and exclude" crlf.swift bom.swift

# the baseline: a string is the same case however it is quoted, a number counts as written
new_repo baseline
source_file a.swift <<'SWIFT'
func f() {
  show("alpha")
  show("alpha")
  show("alpha")
  show(50)
}
SWIFT
commit
run --update-baseline; exits "a baseline from Swift" "$EXIT_CLEAN"
run; clean "the baselined cases"
source_file a.swift <<'SWIFT'
func f() {
  show(#"alpha"#)
  show("""
    alpha
    """)
  show("alpha")
  show(50)
}
SWIFT
run; clean "other quotes are no new case"
source_file a.swift <<'SWIFT'
func f() {
  show("alpha")
  show("alpha")
  show("alpha")
  show("alpha")
  show(50)
}
SWIFT
run; exits "one more of a baselined string" "$EXIT_FINDINGS"
source_file a.swift <<'SWIFT'
func f() {
  show("alpha")
  show("alpha")
  show("alpha")
  show(0x32)
}
SWIFT
run; exits "a number written another way" "$EXIT_FINDINGS"
exit $((fails > 0))
