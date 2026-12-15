# GR-00 · Canonicalization contract (v01)

## 1. Identifiers

- Predicate, entity, domain, context and fixture names match
  `[A-Za-z0-9_][A-Za-z0-9_.:-]*`, ASCII only.
- A variable is `$` followed by an identifier.
- Any other token in a name position is `BAD_IDENTIFIER`.
- Whitespace is ASCII only: space, tab, CR, LF and form feed. Vertical tab is not whitespace.

## 2. Formula surface syntax

```
true | false
(apply P T*)              P is a registered predicate; arity = number of T
(eq T T)
(not F)
(and F F) | (or F F)      binary only
(exists $v D F) | (forall $v D F)
T := $v | entity
```

- Tokens are `(`, `)`, and maximal runs of non-whitespace characters.
- Exactly one expression per input. Anything after it is `SYNTAX`.
- A quantifier variable without a leading `$` is `SYNTAX`. A `$` followed by a bad name is
  `BAD_IDENTIFIER`.

## 3. Canonical form

Single spaces, no comments, no reordering of operands:

```
true | false | (apply P T*) | (eq T T) | (not F) | (and F G) | (or F G)
| (exists $v D F) | (forall $v D F)
```

Inputs that differ only in whitespace have the same canonical form.

## 4. Digest

`formula_digest = SHA-256( "grimoire.formula.v1\n" || canonical )`, as lowercase hex over the
UTF-8 bytes. The Rust kernel and the Python reference both compute it. Agreement on every query
digest is part of the differential gate.

## 5. Registry listing

The registry listing is one line per predicate, `name/arity`, in name order. It is canonical
text. Its SHA-256 is not part of this pass's receipts.

## 6. Fixture format

Line-oriented ASCII UTF-8. Blank lines and lines starting with `#` are ignored. Keywords are
case-sensitive.

```
FIXTURE <id>
PRED <name> <arity>
DOMAIN <name> complete|incomplete [member ...]
ASSERT <ctx> positive|negative <pred> [arg ...]
QUERY <qid> <ctx> <formula, rest of line>
```

- `FIXTURE` starts a new model. Any statement before the first `FIXTURE` is a format error.
- Operation errors do not stop the run. They produce one line each:
  `<fixture>\tline<N>\tOP_ERROR\t<CODE>`.
- A format error (unknown keyword, wrong token count, bad completeness word, non-numeric arity,
  malformed `QUERY`) stops the run. Nothing is printed to stdout, the reason goes to stderr,
  and the exit code is 2.
- Query result: `<fixture>\t<qid>\tRESULT\t<LABEL>\t<pos 0|1>\t<neg 0|1>\t<digest>`.
- Query error: `<fixture>\t<qid>\tERROR\t<CODE>`.
- `QUERY` with an invalid context identifier gives `ERROR BAD_IDENTIFIER` and is not parsed.
