//! Surface syntax: tokenizer, depth- and node-bounded S-expression reader, and translation to
//! untyped raw propositions. Scope, typing and registry checks happen later, in `validate`.
//!
//! Order of failure: the reader reports unbalanced input, depth and node limits as it reads;
//! translation then reports the first reserved head, arity, shape or identifier error in
//! left-to-right order.

use crate::error::{Class, Error};
use crate::ident::{
    canonical_unsigned, check_identifier, MAX_ARITY, MAX_DEPTH, MAX_NODES, RESERVED_HEADS,
};
use crate::types::Literal;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RawTerm {
    Var(String),
    Ref(String),
    Lit(Literal),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RawProp {
    True,
    False,
    Rel {
        predicate: String,
        version: u32,
        bindings: Vec<(String, RawTerm)>,
    },
    Type {
        term: RawTerm,
        concept: String,
    },
    Equal(RawTerm, RawTerm),
    Not(Box<RawProp>),
    And(Vec<RawProp>),
    Or(Vec<RawProp>),
    Exists {
        var: String,
        domain: String,
        body: Box<RawProp>,
    },
    ForAll {
        var: String,
        domain: String,
        body: Box<RawProp>,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum Tok {
    Open,
    Close,
    Atom(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum Sexp {
    Atom(String),
    List(Vec<Sexp>),
}

const PROPOSITION_HEADS: &[&str] = &[
    "true", "false", "rel", "type", "equal", "not", "and", "or", "exists", "forall",
];

fn syntax() -> Error {
    Error::new(Class::InvalidExpression, "SYNTAX")
}

fn reserved(head: &str) -> bool {
    RESERVED_HEADS.contains(&head)
}

fn unsupported(head: &str) -> Error {
    Error::new(Class::UnsupportedInstruction, head)
}

fn tokenize(src: &str) -> Vec<Tok> {
    let mut out = Vec::new();
    let mut cur = String::new();
    for ch in src.chars() {
        if ch == '(' || ch == ')' || ch.is_whitespace() {
            if !cur.is_empty() {
                out.push(Tok::Atom(std::mem::take(&mut cur)));
            }
            if ch == '(' {
                out.push(Tok::Open);
            } else if ch == ')' {
                out.push(Tok::Close);
            }
        } else {
            cur.push(ch);
        }
    }
    if !cur.is_empty() {
        out.push(Tok::Atom(cur));
    }
    out
}

struct Reader {
    toks: Vec<Tok>,
    pos: usize,
    nodes: usize,
}

impl Reader {
    fn count_node(&mut self) -> Result<(), Error> {
        self.nodes += 1;
        if self.nodes > MAX_NODES {
            return Err(Error::new(Class::ResourceLimit, "NODES"));
        }
        Ok(())
    }

    /// `depth` is the number of lists already open around this position.
    fn read(&mut self, depth: usize) -> Result<Sexp, Error> {
        match self.toks.get(self.pos).cloned() {
            Some(Tok::Atom(a)) => {
                self.pos += 1;
                self.count_node()?;
                Ok(Sexp::Atom(a))
            }
            Some(Tok::Open) => {
                if depth + 1 > MAX_DEPTH {
                    return Err(Error::new(Class::ResourceLimit, "DEPTH"));
                }
                self.pos += 1;
                self.count_node()?;
                let mut items = Vec::new();
                loop {
                    match self.toks.get(self.pos).cloned() {
                        Some(Tok::Close) => {
                            self.pos += 1;
                            return Ok(Sexp::List(items));
                        }
                        Some(_) => items.push(self.read(depth + 1)?),
                        None => return Err(syntax()),
                    }
                }
            }
            _ => Err(syntax()),
        }
    }
}

fn read_all(src: &str) -> Result<Sexp, Error> {
    let mut r = Reader {
        toks: tokenize(src),
        pos: 0,
        nodes: 0,
    };
    let s = r.read(0)?;
    if r.pos != r.toks.len() {
        return Err(syntax());
    }
    Ok(s)
}

fn ident(s: &str) -> Result<String, Error> {
    check_identifier(s)?;
    Ok(s.to_string())
}

fn atom_ident(s: &Sexp) -> Result<String, Error> {
    match s {
        Sexp::Atom(a) => ident(a),
        Sexp::List(_) => Err(syntax()),
    }
}

fn var_name(s: &Sexp) -> Result<String, Error> {
    match s {
        Sexp::Atom(a) if a.starts_with('$') => ident(&a[1..]),
        _ => Err(syntax()),
    }
}

/// `PRED@V`, split at the last `@`. `V` is a canonical unsigned decimal that fits in u32.
fn pred_ref(s: &Sexp) -> Result<(String, u32), Error> {
    let a = match s {
        Sexp::Atom(a) => a,
        Sexp::List(_) => return Err(syntax()),
    };
    let (name, ver) = a.rsplit_once('@').ok_or_else(syntax)?;
    let name = ident(name)?;
    if !canonical_unsigned(ver) {
        return Err(syntax());
    }
    let version = ver.parse::<u32>().map_err(|_| syntax())?;
    Ok((name, version))
}

fn term(s: &Sexp) -> Result<RawTerm, Error> {
    // A04-C1: a parenthesized form in term position is an instruction head candidate.
    if let Sexp::List(items) = s {
        if let Some(Sexp::Atom(h)) = items.first() {
            if reserved(h) {
                return Err(unsupported(h));
            }
        }
    }
    match s {
        Sexp::Atom(a) if a.starts_with('$') => Ok(RawTerm::Var(ident(&a[1..])?)),
        Sexp::List(items) => match items.as_slice() {
            [Sexp::Atom(h), Sexp::Atom(e)] if h == "ref" => Ok(RawTerm::Ref(ident(e)?)),
            [Sexp::Atom(h), Sexp::Atom(kind), Sexp::Atom(text)] if h == "value" => {
                Ok(RawTerm::Lit(Literal::parse(kind, text)?))
            }
            // A proposition form where a term belongs.
            [Sexp::Atom(h), ..] if PROPOSITION_HEADS.contains(&h.as_str()) => {
                Err(Error::new(Class::TypeMismatch, "TYPE_TERM"))
            }
            _ => Err(syntax()),
        },
        Sexp::Atom(_) => Err(syntax()),
    }
}

fn prop(s: &Sexp) -> Result<RawProp, Error> {
    match s {
        Sexp::Atom(a) => match a.as_str() {
            "true" => Ok(RawProp::True),
            "false" => Ok(RawProp::False),
            // A bare word is not an instruction head, even when its spelling is reserved.
            _ => Err(syntax()),
        },
        Sexp::List(items) => {
            let head = match items.first() {
                Some(Sexp::Atom(h)) => h.as_str(),
                _ => return Err(syntax()),
            };
            if reserved(head) {
                return Err(unsupported(head));
            }
            let args = &items[1..];
            match head {
                // A term form where a proposition belongs.
                "ref" | "value" => Err(Error::new(Class::TypeMismatch, "TYPE_TERM")),
                "not" => {
                    if args.len() != 1 {
                        return Err(syntax());
                    }
                    Ok(RawProp::Not(Box::new(prop(&args[0])?)))
                }
                "and" | "or" => {
                    if args.len() < 2 {
                        return Err(Error::new(Class::InvalidExpression, "ARITY"));
                    }
                    let ops = args.iter().map(prop).collect::<Result<Vec<_>, _>>()?;
                    Ok(if head == "and" {
                        RawProp::And(ops)
                    } else {
                        RawProp::Or(ops)
                    })
                }
                "exists" | "forall" => {
                    if args.len() != 3 {
                        return Err(syntax());
                    }
                    let var = var_name(&args[0])?;
                    let domain = atom_ident(&args[1])?;
                    let body = Box::new(prop(&args[2])?);
                    Ok(if head == "exists" {
                        RawProp::Exists { var, domain, body }
                    } else {
                        RawProp::ForAll { var, domain, body }
                    })
                }
                "rel" => {
                    if args.is_empty() {
                        return Err(syntax());
                    }
                    let (predicate, version) = pred_ref(&args[0])?;
                    let pairs = &args[1..];
                    if pairs.len() > MAX_ARITY {
                        return Err(Error::new(Class::ResourceLimit, "ARITY"));
                    }
                    let mut bindings = Vec::with_capacity(pairs.len());
                    for p in pairs {
                        match p {
                            Sexp::List(kv) if kv.len() == 2 => {
                                let role = atom_ident(&kv[0])?;
                                let t = term(&kv[1])?;
                                bindings.push((role, t));
                            }
                            _ => return Err(syntax()),
                        }
                    }
                    Ok(RawProp::Rel {
                        predicate,
                        version,
                        bindings,
                    })
                }
                "type" => {
                    if args.len() != 2 {
                        return Err(syntax());
                    }
                    Ok(RawProp::Type {
                        term: term(&args[0])?,
                        concept: atom_ident(&args[1])?,
                    })
                }
                "equal" => {
                    if args.len() != 2 {
                        return Err(syntax());
                    }
                    Ok(RawProp::Equal(term(&args[0])?, term(&args[1])?))
                }
                _ => Err(syntax()),
            }
        }
    }
}

/// Reads and translates one proposition. The text must be exactly one expression.
pub fn parse_prop(src: &str) -> Result<RawProp, Error> {
    prop(&read_all(src)?)
}

/// Reads `(find $x DOMAIN PROPOSITION)`. Returns the variable name, the domain identifier and the body.
pub fn parse_find(src: &str) -> Result<(String, String, RawProp), Error> {
    match read_all(src)? {
        Sexp::List(items)
            if items.len() == 4 && matches!(&items[0], Sexp::Atom(h) if h == "find") =>
        {
            let var = var_name(&items[1])?;
            let domain = atom_ident(&items[2])?;
            let body = prop(&items[3])?;
            Ok((var, domain, body))
        }
        _ => Err(syntax()),
    }
}
