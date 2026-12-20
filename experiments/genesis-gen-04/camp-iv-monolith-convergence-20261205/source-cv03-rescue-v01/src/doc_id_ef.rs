//! Exact channel-wide Elias-Fano storage for strictly increasing internal document ordinals.
//!
//! The format is in-memory and version-scoped to Cartographer CT1. Each channel shares one
//! lower-bit stream and one upper bitvector; 16-byte descriptors identify individual term lists.

use std::mem::size_of;

#[derive(Clone, Copy, Debug, Default)]
#[repr(C)]
struct Descriptor {
    lower_offset_bits: u32,
    upper_offset_bits: u32,
    count: u32,
    lower_width: u8,
    _reserved: [u8; 3],
}

#[derive(Debug, Default)]
pub struct EliasFanoChannel {
    universe: u32,
    lower_bit_len: u32,
    upper_bit_len: u32,
    descriptors: Vec<Descriptor>,
    lower_words: Vec<u64>,
    upper_words: Vec<u64>,
}

#[derive(Clone, Copy, Debug)]
pub struct EliasFanoCursor<'a> {
    channel: &'a EliasFanoChannel,
    descriptor: Descriptor,
    ordinal: u32,
    upper_position: u32,
    previous: Option<u32>,
}

impl EliasFanoChannel {
    pub fn from_lists(lists: Vec<Vec<u32>>, universe: u32) -> Result<Self, &'static str> {
        let mut channel = Self {
            universe,
            descriptors: Vec::with_capacity(lists.len()),
            ..Self::default()
        };
        let mut lower_bits = 0usize;
        let mut upper_bits = 0usize;

        for list in lists {
            if list.len() > universe as usize {
                return Err("posting count exceeds document universe");
            }
            let count = u32::try_from(list.len()).map_err(|_| "posting count exceeds u32")?;
            let width = lower_width(universe, count)?;
            let lower_offset = u32::try_from(lower_bits).map_err(|_| "lower offset exceeds u32 bits")?;
            let upper_offset = u32::try_from(upper_bits).map_err(|_| "upper offset exceeds u32 bits")?;
            let upper_len = upper_length(universe, count, width)?;
            let lower_len = list
                .len()
                .checked_mul(usize::from(width))
                .ok_or("lower stream length overflow")?;
            let lower_end = lower_bits.checked_add(lower_len).ok_or("lower stream offset overflow")?;
            let upper_end = upper_bits.checked_add(upper_len).ok_or("upper stream offset overflow")?;
            if lower_end > u32::MAX as usize || upper_end > u32::MAX as usize {
                return Err("packed stream exceeds the v1 u32 bit-offset domain");
            }
            ensure_words(&mut channel.lower_words, lower_end)?;
            ensure_words(&mut channel.upper_words, upper_end)?;

            let mut previous = None;
            for (ordinal, &document) in list.iter().enumerate() {
                if document >= universe {
                    return Err("document ordinal is outside the declared universe");
                }
                if previous.is_some_and(|value| document <= value) {
                    return Err("document ordinals must be strictly increasing");
                }
                previous = Some(document);

                if width != 0 {
                    let mask = (1u32 << width) - 1;
                    let low = u64::from(document & mask);
                    let low_offset = lower_bits + ordinal * usize::from(width);
                    write_bits(&mut channel.lower_words, low_offset, low, width)?;
                }
                let high = usize::try_from(document >> width).map_err(|_| "upper value overflow")?;
                let set_position = upper_bits
                    .checked_add(high)
                    .and_then(|value| value.checked_add(ordinal))
                    .ok_or("upper set-bit position overflow")?;
                set_bit(&mut channel.upper_words, set_position)?;
            }

            channel.descriptors.push(Descriptor {
                lower_offset_bits: lower_offset,
                upper_offset_bits: upper_offset,
                count,
                lower_width: width,
                _reserved: [0; 3],
            });
            lower_bits = lower_end;
            upper_bits = upper_end;
        }

        channel.lower_bit_len = u32::try_from(lower_bits).map_err(|_| "lower length exceeds u32")?;
        channel.upper_bit_len = u32::try_from(upper_bits).map_err(|_| "upper length exceeds u32")?;
        channel.validate()?;
        Ok(channel)
    }

    pub fn cursor(&self, term: usize) -> Result<EliasFanoCursor<'_>, &'static str> {
        let descriptor = *self.descriptors.get(term).ok_or("term descriptor is out of range")?;
        validate_descriptor(self, descriptor)?;
        Ok(EliasFanoCursor {
            channel: self,
            descriptor,
            ordinal: 0,
            upper_position: descriptor.upper_offset_bits,
            previous: None,
        })
    }

    pub fn term_count(&self) -> usize {
        self.descriptors.len()
    }

    pub fn posting_count(&self) -> usize {
        self.descriptors.iter().map(|row| row.count as usize).sum()
    }

    pub fn retained_bytes(&self) -> usize {
        self.descriptors.capacity() * size_of::<Descriptor>()
            + self.lower_words.capacity() * size_of::<u64>()
            + self.upper_words.capacity() * size_of::<u64>()
    }

    pub fn logical_bytes(&self) -> usize {
        self.descriptors.len() * size_of::<Descriptor>()
            + self.lower_words.len() * size_of::<u64>()
            + self.upper_words.len() * size_of::<u64>()
    }

    pub fn allocation_rows(&self, prefix: &str) -> Vec<(String, usize, usize)> {
        vec![
            (
                format!("{prefix}_descriptors"),
                self.descriptors.len() * size_of::<Descriptor>(),
                self.descriptors.capacity() * size_of::<Descriptor>(),
            ),
            (
                format!("{prefix}_lower_words"),
                self.lower_words.len() * size_of::<u64>(),
                self.lower_words.capacity() * size_of::<u64>(),
            ),
            (
                format!("{prefix}_upper_words"),
                self.upper_words.len() * size_of::<u64>(),
                self.upper_words.capacity() * size_of::<u64>(),
            ),
        ]
    }

    pub fn compact_exact_capacities(&mut self) {
        self.descriptors = std::mem::take(&mut self.descriptors).into_boxed_slice().into_vec();
        self.lower_words = std::mem::take(&mut self.lower_words).into_boxed_slice().into_vec();
        self.upper_words = std::mem::take(&mut self.upper_words).into_boxed_slice().into_vec();
    }

    fn validate(&self) -> Result<(), &'static str> {
        if self.lower_words.len() != word_count(self.lower_bit_len as usize)?
            || self.upper_words.len() != word_count(self.upper_bit_len as usize)?
        {
            return Err("packed stream word count does not match declared bit length");
        }
        let mut next_lower = 0usize;
        let mut next_upper = 0usize;
        for &descriptor in &self.descriptors {
            validate_descriptor(self, descriptor)?;
            if descriptor.lower_offset_bits as usize != next_lower
                || descriptor.upper_offset_bits as usize != next_upper
            {
                return Err("term bit ranges are not contiguous and ordered");
            }
            let upper_len = upper_length(self.universe, descriptor.count, descriptor.lower_width)?;
            let upper_end = next_upper.checked_add(upper_len).ok_or("upper range overflow")?;
            if count_ones(&self.upper_words, next_upper, upper_end)? != descriptor.count as usize {
                return Err("upper bit range has an incorrect set-bit population");
            }
            next_lower = next_lower
                .checked_add(descriptor.count as usize * usize::from(descriptor.lower_width))
                .ok_or("lower range overflow")?;
            next_upper = upper_end;

            let mut cursor = EliasFanoCursor {
                channel: self,
                descriptor,
                ordinal: 0,
                upper_position: descriptor.upper_offset_bits,
                previous: None,
            };
            while cursor.next_checked()?.is_some() {}
        }
        if next_lower != self.lower_bit_len as usize || next_upper != self.upper_bit_len as usize {
            return Err("declared channel bit length does not match term ranges");
        }
        Ok(())
    }
}

impl EliasFanoCursor<'_> {
    pub fn next_checked(&mut self) -> Result<Option<(usize, u32)>, &'static str> {
        if self.ordinal >= self.descriptor.count {
            return Ok(None);
        }
        let upper_start = self.descriptor.upper_offset_bits;
        let upper_end = upper_start
            .checked_add(u32::try_from(upper_length(
                self.channel.universe,
                self.descriptor.count,
                self.descriptor.lower_width,
            )?)
            .map_err(|_| "upper list length exceeds u32")?)
            .ok_or("upper list boundary overflow")?;
        let set_position = find_next_one(
            &self.channel.upper_words,
            self.upper_position,
            upper_end,
        )?
        .ok_or("upper bitvector ended before declared posting count")?;
        let high = set_position
            .checked_sub(upper_start)
            .and_then(|position| position.checked_sub(self.ordinal))
            .ok_or("invalid Elias-Fano upper component")?;
        let lower_offset = self.descriptor.lower_offset_bits as usize
            + self.ordinal as usize * usize::from(self.descriptor.lower_width);
        let low = read_bits(
            &self.channel.lower_words,
            lower_offset,
            self.descriptor.lower_width,
        )?;
        let document = (u64::from(high) << self.descriptor.lower_width) | low;
        let document = u32::try_from(document).map_err(|_| "decoded ordinal exceeds u32")?;
        if document >= self.channel.universe {
            return Err("decoded ordinal is outside the declared universe");
        }
        if self.previous.is_some_and(|previous| document <= previous) {
            return Err("decoded ordinals are not strictly increasing");
        }
        let ordinal = self.ordinal as usize;
        self.ordinal += 1;
        self.upper_position = set_position + 1;
        self.previous = Some(document);
        Ok(Some((ordinal, document)))
    }
}

fn lower_width(universe: u32, count: u32) -> Result<u8, &'static str> {
    if count == 0 {
        return Ok(0);
    }
    if universe == 0 || count > universe {
        return Err("nonempty posting list requires a valid universe");
    }
    let ratio = universe / count;
    Ok((u32::BITS - 1 - ratio.leading_zeros()) as u8)
}

fn upper_length(universe: u32, count: u32, width: u8) -> Result<usize, &'static str> {
    if width > 31 {
        return Err("lower-bit width exceeds v1 format limit");
    }
    if count == 0 {
        return Ok(0);
    }
    if universe == 0 || count > universe {
        return Err("invalid upper-vector universe or posting count");
    }
    let max_high = (universe - 1) >> width;
    (max_high as usize)
        .checked_add(count as usize)
        .ok_or("upper-vector length overflow")
}

fn validate_descriptor(channel: &EliasFanoChannel, descriptor: Descriptor) -> Result<(), &'static str> {
    if descriptor.lower_width > 31 {
        return Err("invalid lower-bit width");
    }
    if descriptor.count > channel.universe {
        return Err("posting count exceeds universe");
    }
    if descriptor.count == 0 && descriptor.lower_width != 0 {
        return Err("empty list has nonzero lower-bit width");
    }
    let lower_end = (descriptor.lower_offset_bits as usize)
        .checked_add(descriptor.count as usize * usize::from(descriptor.lower_width))
        .ok_or("lower descriptor boundary overflow")?;
    let upper_end = (descriptor.upper_offset_bits as usize)
        .checked_add(upper_length(channel.universe, descriptor.count, descriptor.lower_width)?)
        .ok_or("upper descriptor boundary overflow")?;
    if lower_end > channel.lower_bit_len as usize || upper_end > channel.upper_bit_len as usize {
        return Err("descriptor range exceeds packed stream boundary");
    }
    Ok(())
}

fn word_count(bit_len: usize) -> Result<usize, &'static str> {
    bit_len.checked_add(63).map(|bits| bits / 64).ok_or("packed word count overflow")
}

fn ensure_words(words: &mut Vec<u64>, end_bit: usize) -> Result<(), &'static str> {
    let need = word_count(end_bit)?;
    if words.len() < need {
        words.resize(need, 0);
    }
    Ok(())
}

fn write_bits(words: &mut [u64], offset: usize, value: u64, width: u8) -> Result<(), &'static str> {
    if width == 0 {
        return Ok(());
    }
    if width > 32 {
        return Err("packed value width exceeds u32");
    }
    let word = offset / 64;
    let shift = offset % 64;
    let masked = value & ((1u64 << width) - 1);
    let first = words.get_mut(word).ok_or("lower packed write out of bounds")?;
    *first |= masked << shift;
    if shift + usize::from(width) > 64 {
        let next = words.get_mut(word + 1).ok_or("cross-word lower write out of bounds")?;
        *next |= masked >> (64 - shift);
    }
    Ok(())
}

fn read_bits(words: &[u64], offset: usize, width: u8) -> Result<u64, &'static str> {
    if width == 0 {
        return Ok(0);
    }
    if width > 32 {
        return Err("invalid packed value width");
    }
    let word = offset / 64;
    let shift = offset % 64;
    let mut value = *words.get(word).ok_or("lower packed read out of bounds")? >> shift;
    if shift + usize::from(width) > 64 {
        value |= words.get(word + 1).ok_or("cross-word lower read out of bounds")?
            << (64 - shift);
    }
    Ok(value & ((1u64 << width) - 1))
}

fn set_bit(words: &mut [u64], position: usize) -> Result<(), &'static str> {
    let word = words.get_mut(position / 64).ok_or("upper set-bit position out of bounds")?;
    *word |= 1u64 << (position % 64);
    Ok(())
}

fn find_next_one(words: &[u64], start: u32, end: u32) -> Result<Option<u32>, &'static str> {
    let mut position = start as usize;
    let end = end as usize;
    while position < end {
        let word_index = position / 64;
        let shift = position % 64;
        let available = (end - position).min(64 - shift);
        let raw = *words.get(word_index).ok_or("upper packed read out of bounds")? >> shift;
        let mask = if available == 64 { u64::MAX } else { (1u64 << available) - 1 };
        let candidates = raw & mask;
        if candidates != 0 {
            return Ok(Some((position + candidates.trailing_zeros() as usize) as u32));
        }
        position += available;
    }
    Ok(None)
}

fn count_ones(words: &[u64], start: usize, end: usize) -> Result<usize, &'static str> {
    let mut position = start;
    let mut count = 0usize;
    while position < end {
        let word_index = position / 64;
        let shift = position % 64;
        let available = (end - position).min(64 - shift);
        let raw = *words.get(word_index).ok_or("upper count range out of bounds")? >> shift;
        let mask = if available == 64 { u64::MAX } else { (1u64 << available) - 1 };
        count += (raw & mask).count_ones() as usize;
        position += available;
    }
    Ok(count)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decode_all(channel: &EliasFanoChannel) -> Vec<Vec<u32>> {
        (0..channel.term_count())
            .map(|term| {
                let mut cursor = channel.cursor(term).unwrap();
                let mut values = Vec::new();
                while let Some((ordinal, value)) = cursor.next_checked().unwrap() {
                    assert_eq!(ordinal, values.len());
                    values.push(value);
                }
                values
            })
            .collect()
    }

    #[test]
    fn roundtrips_empty_singleton_zero_max_and_cross_word_values() {
        let source = vec![vec![], vec![0], vec![99_999], vec![0, 1, 63, 64, 65, 4_097, 99_999]];
        let channel = EliasFanoChannel::from_lists(source.clone(), 100_000).unwrap();
        assert_eq!(decode_all(&channel), source);
    }

    #[test]
    fn handles_zero_width_dense_and_empty_universe() {
        let dense: Vec<u32> = (0..65).collect();
        let channel = EliasFanoChannel::from_lists(vec![dense.clone()], 65).unwrap();
        assert_eq!(channel.descriptors[0].lower_width, 0);
        assert_eq!(decode_all(&channel), vec![dense]);
        let empty = EliasFanoChannel::from_lists(vec![vec![], vec![]], 0).unwrap();
        assert_eq!(decode_all(&empty), vec![Vec::<u32>::new(), Vec::new()]);
    }

    #[test]
    fn rejects_duplicate_nonmonotone_and_out_of_universe_inputs() {
        assert!(EliasFanoChannel::from_lists(vec![vec![2, 2]], 8).is_err());
        assert!(EliasFanoChannel::from_lists(vec![vec![4, 3]], 8).is_err());
        assert!(EliasFanoChannel::from_lists(vec![vec![8]], 8).is_err());
    }

    #[test]
    fn malformed_descriptor_and_upper_population_fail_closed() {
        let mut channel = EliasFanoChannel::from_lists(vec![vec![1, 3, 7]], 16).unwrap();
        channel.descriptors[0].lower_width = 32;
        assert!(channel.validate().is_err());

        let mut channel = EliasFanoChannel::from_lists(vec![vec![1, 3, 7]], 16).unwrap();
        channel.upper_words.fill(0);
        assert!(channel.validate().is_err());
    }

    #[test]
    fn list_boundaries_are_isolated_when_concatenated_without_word_alignment() {
        let source = vec![vec![0, 3, 9], vec![1], vec![2, 8, 17, 31], vec![]];
        let channel = EliasFanoChannel::from_lists(source.clone(), 32).unwrap();
        assert_eq!(decode_all(&channel), source);
    }
}
