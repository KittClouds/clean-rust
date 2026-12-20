use compact_str::CompactString;

#[derive(Clone, Debug)]
pub(crate) struct TokenOccurrence {
    pub token: CompactString,
    pub position: u32,
    pub segment: u32,
}

pub(crate) fn tokenize(text: &str) -> Vec<TokenOccurrence> {
    let mut output = Vec::with_capacity(text.len() / 6);
    let mut token = String::with_capacity(24);
    tokenize_ascii_fast_into(text, &mut output, &mut token);
    output
}

// Benchmark-only alternative: scan the common ASCII path bytewise and retain
// Rust's Unicode classification/lowercase behavior for non-ASCII characters.
fn tokenize_ascii_fast_into(text: &str, output: &mut Vec<TokenOccurrence>, token: &mut String) {
    output.clear();
    token.clear();
    let bytes = text.as_bytes();
    let mut cursor = 0;
    let mut position = 0_u32;
    let mut segment = 0_u32;
    while cursor < bytes.len() {
        let byte = bytes[cursor];
        if byte.is_ascii() {
            if byte.is_ascii_alphanumeric() || byte == b'_' {
                token.push((byte as char).to_ascii_lowercase());
            } else {
                flush(token, output, &mut position, segment);
                if matches!(byte, b'.' | b'!' | b'?' | b'\n' | b'\r') {
                    segment = segment.saturating_add(1);
                }
            }
            cursor += 1;
            continue;
        }
        let character = text[cursor..]
            .chars()
            .next()
            .expect("cursor remains on a UTF-8 boundary");
        if character.is_alphanumeric() || character == '_' {
            token.extend(character.to_lowercase());
        } else {
            flush(token, output, &mut position, segment);
            if matches!(character, '.' | '!' | '?' | '\n' | '\r') {
                segment = segment.saturating_add(1);
            }
        }
        cursor += character.len_utf8();
    }
    flush(token, output, &mut position, segment);
}

pub(crate) fn tokenize_into(text: &str, output: &mut Vec<TokenOccurrence>, token: &mut String) {
    output.clear();
    token.clear();
    let mut position = 0_u32;
    let mut segment = 0_u32;

    for character in text.chars() {
        if character.is_alphanumeric() || character == '_' {
            token.extend(character.to_lowercase());
            continue;
        }

        flush(token, output, &mut position, segment);
        if matches!(character, '.' | '!' | '?' | '\n' | '\r') {
            segment = segment.saturating_add(1);
        }
    }
    flush(token, output, &mut position, segment);
}

fn flush(token: &mut String, output: &mut Vec<TokenOccurrence>, position: &mut u32, segment: u32) {
    if token.is_empty() {
        return;
    }
    output.push(TokenOccurrence {
        token: CompactString::from(token.as_str()),
        position: *position,
        segment,
    });
    *position = position.saturating_add(1);
    token.clear();
}

#[cfg(test)]
mod tests {
    use super::{tokenize, tokenize_ascii_fast_into, tokenize_into, TokenOccurrence};

    #[test]
    fn preserves_positions_and_sentence_segments_without_bit_packing() {
        let tokens = tokenize("Red dragon. Blue dragon!");
        let observed = tokens
            .iter()
            .map(|token| (token.token.as_str(), token.position, token.segment))
            .collect::<Vec<_>>();
        assert_eq!(
            observed,
            vec![
                ("red", 0, 0),
                ("dragon", 1, 0),
                ("blue", 2, 1),
                ("dragon", 3, 1),
            ]
        );
    }

    #[test]
    fn segment_ids_do_not_overflow_a_twenty_bit_mask() {
        let text = (0..80)
            .map(|index| format!("sentence{index}."))
            .collect::<String>();
        let tokens = tokenize(&text);
        assert_eq!(tokens.last().map(|token| token.segment), Some(79));
    }

    #[test]
    fn ascii_fast_path_matches_unicode_reference() {
        for text in [
            "CHAPTER 1\r\nIn the beginning, Enoch walked. Names_42 and O'Neil!\n",
            "Straße İSTANBUL Καλημέρα 中文.",
            "",
        ] {
            let mut expected = Vec::<TokenOccurrence>::new();
            let mut expected_token = String::with_capacity(24);
            tokenize_into(text, &mut expected, &mut expected_token);
            let mut actual = Vec::<TokenOccurrence>::new();
            let mut actual_token = String::with_capacity(24);
            tokenize_ascii_fast_into(text, &mut actual, &mut actual_token);
            let actual = actual
                .iter()
                .map(|item| (item.token.as_str(), item.position, item.segment))
                .collect::<Vec<_>>();
            let expected = expected
                .iter()
                .map(|item| (item.token.as_str(), item.position, item.segment))
                .collect::<Vec<_>>();
            assert_eq!(actual, expected);
        }
    }
}
