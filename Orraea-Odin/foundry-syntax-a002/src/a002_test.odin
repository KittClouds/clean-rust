package foundry_syntax_a002

import "core:testing"
import fc "../../foundry-catalog-a002/src"

@(test)
test_comments_strings_and_lifetimes :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	same :: proc(a, b: string, lang: fc.Lang_Tag) -> bool {
		_, x := read_code(a, lang)
		_, y := read_code(b, lang)
		return x == y
	}
	testing.expect(t, same("a // x\nb /* 1 /* 2 */ 3 */ c", "a  b\n\n c", .Odin))
	testing.expect(t, !same(`f("//a")`, `f("//b")`, .Odin))
	testing.expect(t, !same("f(`//a`)", "f(`//b`)", .Odin))
	testing.expect(t, !same(`f("a b")`, `f("ab")`, .Rust))
	testing.expect(t, !same(`x = "#a"`, `x = "#b"`, .Python))
	testing.expect(t, same("x = 1 # one", "x = 1", .Python))
	testing.expect(t, !same("if a:\n    b()\nc()", "if a:\n    b()\n    c()", .Python))
	testing.expect(t, !same(`r#"say "//a" "#`, `r#"say "//b" "#`, .Rust))
	testing.expect(t, same("fn f<'a>(x: &'a str) {} // one", "fn f<'a>(x: &'a str) {} // two", .Rust))
	testing.expect(t, same(`let q = '"'; // one`, `let q = '"'; // two`, .Rust))
	testing.expect(t, same(`q := '"' // one`, `q := '"' // two`, .Odin))

	code, _ := read_code("a(\"b()\") // c()\nd()", .Odin)
	testing.expect_value(t, code, "a(\"   \")       \nd()")
	for src in ([?]string{"\"", "'", "`", "/*", "r#\"", "r", "\"\\", "'\\", `"""`, "//", "#", "'''"}) {
		for lang in ([?]fc.Lang_Tag{.Odin, .Rust, .Python}) { // unfinished text must not run past the end
			masked, _ := read_code(src, lang)
			testing.expect_value(t, len(masked), len(src))
		}
	}
}
