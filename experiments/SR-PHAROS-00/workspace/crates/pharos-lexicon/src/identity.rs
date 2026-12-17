//! Authority-qualified identity references (contract A1, rule 5).
//!
//! An identity is never a bare integer. It is the triple of the authority instance that owns it,
//! the namespace in which its local identifier is meaningful, and the local identifier itself.

use std::fmt;

/// Separator used only inside the store's opaque entry key. It is a control character, so no
/// authority id, namespace or label can contain it.
pub const FIELD_SEPARATOR: char = '\u{1f}';

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum IdentityError {
    /// Empty, or contains a control character.
    InvalidToken(String),
    /// An encoded identity that does not decode.
    Malformed(String),
}

impl fmt::Display for IdentityError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            IdentityError::InvalidToken(token) => write!(f, "invalid identity token {token:?}"),
            IdentityError::Malformed(encoded) => {
                write!(f, "malformed identity reference {encoded:?}")
            }
        }
    }
}

impl std::error::Error for IdentityError {}

/// Validates an authority id or namespace: non-empty, no control characters.
pub fn validate_token(token: &str) -> Result<(), IdentityError> {
    if token.is_empty() || token.chars().any(char::is_control) {
        Err(IdentityError::InvalidToken(token.to_owned()))
    } else {
        Ok(())
    }
}

/// One authority instance: the identifier it is known by, and the namespace of the local
/// identifiers it issues.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct AuthorityInstance {
    pub id: String,
    pub namespace: String,
}

impl AuthorityInstance {
    pub fn new(id: &str, namespace: &str) -> Result<Self, IdentityError> {
        validate_token(id)?;
        validate_token(namespace)?;
        Ok(Self {
            id: id.to_owned(),
            namespace: namespace.to_owned(),
        })
    }
}

/// A fully qualified identity: authority instance, namespace and local identifier.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct IdentityRef {
    pub authority: String,
    pub namespace: String,
    pub local_id: u64,
}

impl IdentityRef {
    /// The identity `local_id` issued by `instance`.
    pub fn of(instance: &AuthorityInstance, local_id: u64) -> Self {
        Self {
            authority: instance.id.clone(),
            namespace: instance.namespace.clone(),
            local_id,
        }
    }

    /// Encodes the reference as the store's opaque entry key.
    pub(crate) fn encode(&self) -> String {
        format!(
            "{}{FIELD_SEPARATOR}{}{FIELD_SEPARATOR}{}",
            self.authority, self.namespace, self.local_id
        )
    }

    /// The opaque store key for this identity. Exposed for audit and tests only: callers must not
    /// build keys by hand, and the store treats the value as opaque.
    #[doc(hidden)]
    pub fn store_key(&self) -> String {
        self.encode()
    }

    /// Decodes a store entry key produced by [`IdentityRef::encode`].
    pub(crate) fn decode(encoded: &str) -> Result<Self, IdentityError> {
        let mut iter = encoded.split(FIELD_SEPARATOR);
        let Some(authority) = iter.next() else {
            return Err(IdentityError::Malformed(encoded.to_owned()));
        };
        let Some(namespace) = iter.next() else {
            return Err(IdentityError::Malformed(encoded.to_owned()));
        };
        let Some(id_str) = iter.next() else {
            return Err(IdentityError::Malformed(encoded.to_owned()));
        };
        if iter.next().is_some() {
            return Err(IdentityError::Malformed(encoded.to_owned()));
        }
        let local_id = id_str
            .parse::<u64>()
            .map_err(|_| IdentityError::Malformed(encoded.to_owned()))?;
        Ok(Self {
            authority: authority.to_owned(),
            namespace: namespace.to_owned(),
            local_id,
        })
    }
}

impl fmt::Display for IdentityRef {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}/{}#{}", self.authority, self.namespace, self.local_id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encoding_round_trips_and_is_authority_qualified() {
        let a = AuthorityInstance::new("registry-a", "phoenix.registry.entity/v1").unwrap();
        let b = AuthorityInstance::new("coordinator-b", "phoenix.registry.entity/v1").unwrap();
        let ra = IdentityRef::of(&a, 7);
        let rb = IdentityRef::of(&b, 7);
        assert_ne!(
            ra.encode(),
            rb.encode(),
            "same local id, different authority"
        );
        assert_eq!(IdentityRef::decode(&ra.encode()).unwrap(), ra);
    }

    #[test]
    fn control_characters_and_empty_tokens_are_refused() {
        assert!(AuthorityInstance::new("", "ns").is_err());
        assert!(AuthorityInstance::new("a\u{1f}b", "ns").is_err());
        assert!(AuthorityInstance::new("a", "n\ts").is_err());
    }
}
