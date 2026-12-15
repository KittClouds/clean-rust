//! Formula surface syntax, parser and canonical printer.
//! Contract: `GR00-CANONICALIZATION-CONTRACT-V01.md` sections 1-3.

use crate::atom::{is_identifier, Atom, Registry, Term};
use crate::KernelError;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Formula {
    True,
    False,
    Apply(Atom),
    Equal(Term, Term),
    Not(Box<Formula>),
    And(Box<Formula>, Box<Formula>),
    Or(Box<Formula>, Box<Formula>),
    Exists {
        variable: String,
        domain: String,
        body: Box<Formula>,
    },
    ForAll {
        variable: String,
        domain: String,
        body: Box<Formula>,
    },
}

#[derive(Debug)]
enum Sexpr {
    Symbol(String),
    List(Vec<Sexpr>),
}

fn tokenize(src: &str) -> Vec<String> {
    let mut tokens = Vec::new();
    let mut current = String::new();
    for ch in src.chars() {
        if ch == '(' || ch == ')' {
            if !current.is_empty() {
                tokens.push(std::mem::take(&mut current));
            }
            tokens.push(ch.to_string());
        } else if ch.is_ascii_whitespace() {
            if !current.is_empty() {
                tokens.push(std::mem::take(&mut current));
            }
        } else {
            current.push(ch);
        }
    }
    if !current.is_empty() {
        tokens.push(current);
    }
    tokens
}

fn read(tokens: &[String], pos: &mut usize) -> Result<Sexpr, KernelError> {
    let token = tokens
        .get(*pos)
        .ok_or_else(|| KernelError::Syntax("unexpected end of input".into()))?;
    *pos += 1;
    match token.as_str() {
        "(" => {
            let mut items = Vec::new();
            loop {
                match tokens.get(*pos).map(String::as_str) {
                    None => return Err(KernelError::Syntax("unclosed list".into())),
                    Some(")") => {
                        *pos += 1;
                        return Ok(Sexpr::List(items));
                    }
                    Some(_) => items.push(read(tokens, pos)?),
                }
            }
        }
        ")" => Err(KernelError::Syntax("unexpected ')'".into())),
        other => Ok(Sexpr::Symbol(other.to_string())),
    }
}

/// Parses one formula. Errors follow the order: syntax, identifiers, predicate, arity.
pub fn parse(src: &str, registry: &Registry) -> Result<Formula, KernelError> {
    let tokens = tokenize(src);
    let mut pos = 0;
    let tree = read(&tokens, &mut pos)?;
    if pos != tokens.len() {
        return Err(KernelError::Syntax("trailing tokens".into()));
    }
    to_formula(&tree, registry)
}

fn symbol(node: &Sexpr) -> Result<&str, KernelError> {
    match node {
        Sexpr::Symbol(text) => Ok(text.as_str()),
        Sexpr::List(_) => Err(KernelError::Syntax("expected a symbol".into())),
    }
}

fn term(node: &Sexpr) -> Result<Term, KernelError> {
    let text = symbol(node)?;
    if let Some(name) = text.strip_prefix('$') {
        if is_identifier(name) {
            Ok(Term::Variable(name.to_string()))
        } else {
            Err(KernelError::BadIdentifier(text.to_string()))
        }
    } else if is_identifier(text) {
        Ok(Term::Entity(text.to_string()))
    } else {
        Err(KernelError::BadIdentifier(text.to_string()))
    }
}

fn to_formula(node: &Sexpr, registry: &Registry) -> Result<Formula, KernelError> {
    match node {
        Sexpr::Symbol(text) => match text.as_str() {
            "true" => Ok(Formula::True),
            "false" => Ok(Formula::False),
            _ => Err(KernelError::Syntax("bare symbol is not a formula".into())),
        },
        Sexpr::List(items) => {
            let head = match items.first() {
                Some(first) => symbol(first)?,
                None => return Err(KernelError::Syntax("empty list".into())),
            };
            let args = &items[1..];
            match (head, args.len()) {
                ("not", 1) => Ok(Formula::Not(Box::new(to_formula(&args[0], registry)?))),
                ("and", 2) => {
                    let left = to_formula(&args[0], registry)?;
                    let right = to_formula(&args[1], registry)?;
                    Ok(Formula::And(Box::new(left), Box::new(right)))
                }
                ("or", 2) => {
                    let left = to_formula(&args[0], registry)?;
                    let right = to_formula(&args[1], registry)?;
                    Ok(Formula::Or(Box::new(left), Box::new(right)))
                }
                ("eq", 2) => {
                    let left = term(&args[0])?;
                    let right = term(&args[1])?;
                    Ok(Formula::Equal(left, right))
                }
                ("exists", 3) | ("forall", 3) => {
                    let raw = symbol(&args[0])?;
                    let variable = raw
                        .strip_prefix('$')
                        .ok_or_else(|| KernelError::Syntax("quantifier variable needs $".into()))?;
                    if !is_identifier(variable) {
                        return Err(KernelError::BadIdentifier(raw.to_string()));
                    }
                    let domain = symbol(&args[1])?;
                    if !is_identifier(domain) {
                        return Err(KernelError::BadIdentifier(domain.to_string()));
                    }
                    let body = Box::new(to_formula(&args[2], registry)?);
                    let variable = variable.to_string();
                    let domain = domain.to_string();
                    if head == "exists" {
                        Ok(Formula::Exists {
                            variable,
                            domain,
                            body,
                        })
                    } else {
                        Ok(Formula::ForAll {
                            variable,
                            domain,
                            body,
                        })
                    }
                }
                ("apply", n) if n >= 1 => {
                    let predicate = symbol(&args[0])?;
                    let terms = args[1..]
                        .iter()
                        .map(term)
                        .collect::<Result<Vec<Term>, KernelError>>()?;
                    Ok(Formula::Apply(registry.apply(predicate, terms)?))
                }
                _ => Err(KernelError::Syntax("unknown form or wrong arity".into())),
            }
        }
    }
}

fn term_text(term: &Term) -> String {
    match term {
        Term::Entity(name) => name.clone(),
        Term::Variable(name) => format!("${name}"),
    }
}

impl Formula {
    /// Canonical single-spaced form. Operand order is preserved.
    pub fn canonical(&self) -> String {
        match self {
            Formula::True => "true".to_string(),
            Formula::False => "false".to_string(),
            Formula::Apply(atom) => {
                let mut out = format!("(apply {}", atom.signature.name);
                for binding in &atom.bindings {
                    out.push(' ');
                    out.push_str(&term_text(binding));
                }
                out.push(')');
                out
            }
            Formula::Equal(left, right) => {
                format!("(eq {} {})", term_text(left), term_text(right))
            }
            Formula::Not(inner) => format!("(not {})", inner.canonical()),
            Formula::And(left, right) => {
                format!("(and {} {})", left.canonical(), right.canonical())
            }
            Formula::Or(left, right) => {
                format!("(or {} {})", left.canonical(), right.canonical())
            }
            Formula::Exists {
                variable,
                domain,
                body,
            } => format!("(exists ${variable} {domain} {})", body.canonical()),
            Formula::ForAll {
                variable,
                domain,
                body,
            } => format!("(forall ${variable} {domain} {})", body.canonical()),
        }
    }
}
