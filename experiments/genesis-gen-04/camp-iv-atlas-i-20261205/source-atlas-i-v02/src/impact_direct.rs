//! Quicksilver Q2: exact term-local impact palettes with packed local identifiers.
//!
//! Unlike Alchemist A1-P, palette entries are the original IEEE-754 `u32` patterns rather than
//! identifiers into a channel-global dictionary. No floating-point operation occurs here.

use std::convert::TryFrom;

#[repr(C)]
#[derive(Clone, Copy, Debug, Default)]
struct DirectTermMeta {
    code_bit_offset: u32,
    palette_offset: u32,
    posting_count: u32,
    palette_len: u16,
    code_width: u8,
    flags: u8,
}

const _: () = assert!(std::mem::size_of::<DirectTermMeta>() == 16);

#[derive(Clone, Debug, Default)]
pub(crate) struct DirectImpactChannel {
    palettes: Box<[u32]>,
    terms: Box<[DirectTermMeta]>,
    posting_codes: Box<[u8]>,
    posting_code_bit_len: u32,
}

#[derive(Clone, Copy)]
pub(crate) struct DirectImpactTermDecoder<'a> {
    palettes: &'a [u32],
    posting_codes: &'a [u8],
    posting_count: usize,
    code_bit_offset: usize,
    palette_offset: usize,
    palette_len: usize,
    code_width: u8,
}

impl DirectImpactChannel {
    pub(crate) fn empty() -> Self {
        Self::default()
    }

    pub(crate) fn from_rows(rows: Vec<Vec<u32>>) -> Result<Self, String> {
        let mut total_code_bits = 0usize;
        let mut total_palette_entries = 0usize;
        let mut scratch = Vec::new();
        for row in &rows {
            if row.len() > u32::MAX as usize {
                return Err("term posting count exceeds u32".into());
            }
            scratch.clear();
            scratch.extend_from_slice(row);
            scratch.sort_unstable();
            scratch.dedup();
            if scratch.len() > u16::MAX as usize {
                return Err("term palette exceeds u16 entries".into());
            }
            total_palette_entries = total_palette_entries.checked_add(scratch.len())
                .ok_or_else(|| "palette entry count overflow".to_string())?;
            let width = width_for(scratch.len());
            total_code_bits = total_code_bits
                .checked_add(row.len().checked_mul(width as usize)
                    .ok_or_else(|| "posting code bit count overflow".to_string())?)
                .ok_or_else(|| "posting code bit count overflow".to_string())?;
        }
        let mut palettes = Vec::with_capacity(total_palette_entries);
        let mut posting_codes = vec![0u8; bytes_for(total_code_bits)];
        let mut terms = Vec::with_capacity(rows.len());
        let mut local = Vec::new();
        let mut code_offset = 0usize;

        for row in &rows {
            if row.len() > u32::MAX as usize {
                return Err("term posting count exceeds u32".into());
            }
            local.clear();
            local.extend_from_slice(row);
            local.sort_unstable();
            local.dedup();
            let palette_len = u16::try_from(local.len())
                .map_err(|_| "term palette exceeds u16 entries".to_string())?;
            let code_width = width_for(local.len());
            let palette_offset = palettes.len();
            let meta = DirectTermMeta {
                code_bit_offset: u32::try_from(code_offset)
                    .map_err(|_| "posting code offset exceeds u32 bits".to_string())?,
                palette_offset: u32::try_from(palette_offset)
                    .map_err(|_| "palette offset exceeds u32 entries".to_string())?,
                posting_count: row.len() as u32,
                palette_len,
                code_width,
                flags: 0,
            };
            palettes.extend_from_slice(&local);
            for &bits in row {
                let local_id = local.binary_search(&bits)
                    .map_err(|_| "posting pattern missing from term palette".to_string())?;
                put_bits(&mut posting_codes, code_offset, local_id as u32, code_width)?;
                code_offset = code_offset.checked_add(code_width as usize)
                    .ok_or_else(|| "posting code offset overflow".to_string())?;
            }
            terms.push(meta);
        }
        if code_offset != total_code_bits {
            return Err("internal posting code length disagreement".into());
        }
        Ok(Self {
            palettes: palettes.into_boxed_slice(),
            terms: terms.into_boxed_slice(),
            posting_codes: posting_codes.into_boxed_slice(),
            posting_code_bit_len: u32::try_from(total_code_bits)
                .map_err(|_| "posting code bit length exceeds u32".to_string())?,
        })
    }

    pub(crate) fn term_decoder(
        &self,
        term: usize,
        posting_count: usize,
    ) -> Result<DirectImpactTermDecoder<'_>, String> {
        let meta = *self.terms.get(term).ok_or_else(|| "term outside impact metadata".to_string())?;
        if posting_count != meta.posting_count as usize {
            return Err("declared posting count does not match term metadata".into());
        }
        if meta.flags != 0 {
            return Err("unknown term metadata flags".into());
        }
        if meta.code_width > 16 {
            return Err("local code width exceeds supported palette domain".into());
        }
        let code_bits = (meta.posting_count as usize)
            .checked_mul(meta.code_width as usize)
            .ok_or_else(|| "posting code range overflow".to_string())?;
        let code_end = (meta.code_bit_offset as usize)
            .checked_add(code_bits)
            .ok_or_else(|| "posting code range overflow".to_string())?;
        if code_end > self.posting_code_bit_len as usize {
            return Err("declared posting code range exceeds exact bit length".into());
        }
        let palette_start = meta.palette_offset as usize;
        let palette_end = palette_start.checked_add(meta.palette_len as usize)
            .ok_or_else(|| "palette range overflow".to_string())?;
        if palette_end > self.palettes.len() {
            return Err("declared palette range exceeds exact entry count".into());
        }
        if meta.posting_count != 0 && meta.code_width == 0 && meta.palette_len != 1 {
            return Err("zero-width term code does not have a singleton palette".into());
        }
        if meta.code_width != width_for(meta.palette_len as usize) {
            return Err("local code width does not match palette cardinality".into());
        }
        crate::qs_access::decoder_init(meta.code_width, posting_count);
        Ok(DirectImpactTermDecoder {
            palettes: &self.palettes,
            posting_codes: &self.posting_codes,
            posting_count,
            code_bit_offset: meta.code_bit_offset as usize,
            palette_offset: palette_start,
            palette_len: meta.palette_len as usize,
            code_width: meta.code_width,
        })
    }

    pub(crate) fn decode(&self, term: usize, ordinal: usize, count: usize) -> Result<u32, String> {
        self.term_decoder(term, count)?.decode(ordinal)
    }

    pub(crate) fn retained_bytes(&self) -> usize {
        self.palettes.len() * 4
            + self.terms.len() * std::mem::size_of::<DirectTermMeta>()
            + self.posting_codes.len()
    }

    pub(crate) fn allocation_rows(&self, name: &str) -> Vec<(String, usize, usize)> {
        [
            ("direct_term_metadata", self.terms.len() * 16),
            ("direct_palette_bits", self.palettes.len() * 4),
            ("direct_posting_codes", self.posting_codes.len()),
        ]
        .into_iter()
        .map(|(component, bytes)| (format!("impact_{name}_{component}"), bytes, bytes))
        .collect()
    }

    #[cfg(test)]
    fn corrupt_palette_offset(&mut self, term: usize, offset: u32) {
        self.terms[term].palette_offset = offset;
    }

    #[cfg(test)]
    fn corrupt_code_width(&mut self, term: usize, width: u8) {
        self.terms[term].code_width = width;
    }

    #[cfg(test)]
    fn corrupt_code_offset(&mut self, term: usize, offset: u32) {
        self.terms[term].code_bit_offset = offset;
    }
}

impl DirectImpactTermDecoder<'_> {
    #[inline]
    pub(crate) fn decode(&self, ordinal: usize) -> Result<u32, String> {
        if ordinal >= self.posting_count {
            return Err("posting ordinal outside term list".into());
        }
        let local_id = if self.code_width == 0 {
            0
        } else {
            let bit = self.code_bit_offset.checked_add(
                ordinal.checked_mul(self.code_width as usize)
                    .ok_or_else(|| "posting code offset overflow".to_string())?,
            ).ok_or_else(|| "posting code offset overflow".to_string())?;
            get_bits(self.posting_codes, bit, self.code_width)? as usize
        };
        crate::qs_access::decode(self.code_width, self.code_width != 0);
        if local_id >= self.palette_len {
            return Err("posting code refers outside local palette".into());
        }
        crate::qs_access::direct_palette_read();
        let palette_index = self.palette_offset.checked_add(local_id)
            .ok_or_else(|| "palette index overflow".to_string())?;
        self.palettes.get(palette_index).copied()
            .ok_or_else(|| "palette entry outside exact palette".to_string())
    }
}

#[derive(Clone, Debug, Default)]
pub(crate) struct DirectImpactStore {
    channels: [DirectImpactChannel; 5],
}

impl DirectImpactStore {
    pub(crate) fn new(channels: [DirectImpactChannel; 5]) -> Self {
        Self { channels }
    }

    pub(crate) fn decode(&self, channel: usize, term: usize, ordinal: usize, count: usize) -> Result<u32, String> {
        self.channels.get(channel).ok_or_else(|| "channel outside impact store".to_string())?
            .decode(term, ordinal, count)
    }

    pub(crate) fn term_decoder(&self, channel: usize, term: usize, count: usize) -> Result<DirectImpactTermDecoder<'_>, String> {
        self.channels.get(channel).ok_or_else(|| "channel outside impact store".to_string())?
            .term_decoder(term, count)
    }

    pub(crate) fn retained_bytes(&self) -> usize {
        self.channels.iter().map(DirectImpactChannel::retained_bytes).sum()
    }

    pub(crate) fn allocation_rows(&self) -> Vec<(String, usize, usize)> {
        ["lexical", "alias", "morph", "stem", "compound"]
            .into_iter().zip(self.channels.iter())
            .flat_map(|(name, store)| store.allocation_rows(name))
            .collect()
    }
}

fn width_for(cardinality: usize) -> u8 {
    if cardinality <= 1 { 0 } else { (usize::BITS - (cardinality - 1).leading_zeros()) as u8 }
}

fn bytes_for(bits: usize) -> usize {
    bits.saturating_add(7) / 8
}

fn put_bits(out: &mut [u8], offset: usize, value: u32, width: u8) -> Result<(), String> {
    if width > 16 || (width < 32 && value >= (1u32 << width)) {
        return Err("value does not fit declared local code width".into());
    }
    for bit in 0..width as usize {
        let at = offset.checked_add(bit).ok_or_else(|| "bit offset overflow".to_string())?;
        let byte = out.get_mut(at / 8).ok_or_else(|| "truncated destination code stream".to_string())?;
        if value & (1 << bit) != 0 { *byte |= 1 << (at % 8); }
    }
    Ok(())
}

fn get_bits(input: &[u8], offset: usize, width: u8) -> Result<u32, String> {
    if width > 16 { return Err("declared local code width exceeds u16 palette".into()); }
    if width == 0 { return Ok(0); }
    let start = offset / 8;
    let shift = offset % 8;
    let end_bit = offset.checked_add(width as usize).ok_or_else(|| "bit offset overflow".to_string())?;
    let end = end_bit.div_ceil(8);
    let bytes = input.get(start..end).ok_or_else(|| "truncated posting code stream".to_string())?;
    let mut word = 0u64;
    for (index, &byte) in bytes.iter().enumerate() { word |= u64::from(byte) << (index * 8); }
    Ok(((word >> shift) & ((1u64 << width) - 1)) as u32)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exact_roundtrip_preserves_arbitrary_patterns_and_boundaries() {
        let rows = vec![
            vec![0, 0x8000_0000, 1, 0x7f80_0000, 0xff80_0000, 0x7fc0_0001,
                0x7fc0_0002, 0x3f80_0000, 0x3f80_0001, 0x3f80_0000],
            vec![0xdead_beef],
            vec![],
            vec![11, 12, 13, 14, 15, 16, 17],
        ];
        let codec = DirectImpactChannel::from_rows(rows.clone()).unwrap();
        for (term, row) in rows.iter().enumerate() {
            for (ordinal, bits) in row.iter().enumerate() {
                assert_eq!(codec.decode(term, ordinal, row.len()).unwrap(), *bits);
            }
        }
        assert!(codec.term_decoder(2, 0).unwrap().decode(0).is_err());
        assert_eq!(std::mem::size_of::<DirectTermMeta>(), 16);
    }

    #[test]
    fn invalid_lengths_palette_offsets_and_widths_fail_closed() {
        let mut codec = DirectImpactChannel::from_rows(vec![vec![11, 12, 13]]).unwrap();
        assert!(codec.term_decoder(0, 2).is_err());
        codec.corrupt_palette_offset(0, u32::MAX);
        assert!(codec.term_decoder(0, 3).is_err());

        let mut codec = DirectImpactChannel::from_rows(vec![vec![11, 12, 13]]).unwrap();
        codec.corrupt_code_width(0, 1);
        assert!(codec.term_decoder(0, 3).is_err());
    }

    #[test]
    fn zero_width_constant_and_packed_tail_are_exact() {
        let rows = vec![vec![0x8000_0000; 31], vec![1, 2, 3, 4, 5]];
        let codec = DirectImpactChannel::from_rows(rows.clone()).unwrap();
        for (term, row) in rows.iter().enumerate() {
            for (ordinal, bits) in row.iter().enumerate() {
                assert_eq!(codec.decode(term, ordinal, row.len()).unwrap(), *bits);
            }
        }
    }

    #[test]
    fn invalid_local_identifier_and_truncated_stream_fail_closed() {
        let mut invalid_id = DirectImpactChannel::from_rows(vec![vec![11, 12, 13]]).unwrap();
        // Cardinality 3 uses two bits, so 0b11 is outside the three-entry palette.
        invalid_id.posting_codes[0] |= 0b11;
        assert!(invalid_id.decode(0, 0, 3).is_err());

        let mut truncated = DirectImpactChannel::from_rows(vec![vec![11, 12, 13]]).unwrap();
        truncated.posting_codes = Box::new([]);
        assert!(truncated.decode(0, 0, 3).is_err());
    }

    #[test]
    fn overflowing_code_offset_fails_closed() {
        let mut codec = DirectImpactChannel::from_rows(vec![vec![11, 12, 13]]).unwrap();
        codec.corrupt_code_offset(0, u32::MAX);
        assert!(codec.term_decoder(0, 3).is_err());
    }
}
