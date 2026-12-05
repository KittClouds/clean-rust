use crate::{invalid, Result};
use memchr::memchr_iter;

#[derive(Clone, Debug, Eq, PartialEq)]
pub(crate) struct BookSpan {
    pub(crate) number: u32,
    pub(crate) start: usize,
    pub(crate) end: usize,
    pub(crate) first_chapter: usize,
    pub(crate) chapter_count: usize,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub(crate) struct ChapterSpan {
    pub(crate) book: u32,
    pub(crate) number: u32,
    pub(crate) heading_start: usize,
    pub(crate) body_start: usize,
    pub(crate) end: usize,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub(crate) struct Structure {
    pub(crate) books: Vec<BookSpan>,
    pub(crate) chapters: Vec<ChapterSpan>,
    pub(crate) physical_lines: usize,
    pub(crate) preamble_bytes: usize,
}

pub(crate) fn parse_reference(source: &str) -> Result<Structure> {
    let mut state = ParseState::default();
    let mut offset = 0;
    for raw_line in source.split_inclusive('\n') {
        let line = trim_line_ending(raw_line);
        let after = offset + raw_line.len();
        state.push_line(line, offset, after)?;
        state.physical_lines += 1;
        offset = after;
    }
    if offset < source.len() {
        state.push_line(&source[offset..], offset, source.len())?;
        state.physical_lines += 1;
    }
    state.finish(source.len())
}

pub(crate) fn parse_memchr(source: &str) -> Result<Structure> {
    let bytes = source.as_bytes();
    let mut state = ParseState::default();
    let mut line_start = 0;
    for newline in memchr_iter(b'\n', bytes) {
        let mut line_end = newline;
        if line_end > line_start && bytes[line_end - 1] == b'\r' {
            line_end -= 1;
        }
        let line = std::str::from_utf8(&bytes[line_start..line_end])?;
        state.push_line(line, line_start, newline + 1)?;
        state.physical_lines += 1;
        line_start = newline + 1;
    }
    if line_start < bytes.len() {
        let line = std::str::from_utf8(&bytes[line_start..])?;
        state.push_line(line, line_start, bytes.len())?;
        state.physical_lines += 1;
    }
    state.finish(bytes.len())
}

pub(crate) fn validate_structure(source: &str, structure: &Structure) -> Result<()> {
    validate_structure_len(source.len(), structure)?;
    for chapter in &structure.chapters {
        source
            .get(chapter.heading_start..chapter.body_start)
            .ok_or_else(|| invalid("chapter heading range is not a UTF-8 boundary"))?;
        source
            .get(chapter.body_start..chapter.end)
            .ok_or_else(|| invalid("chapter body range is not a UTF-8 boundary"))?;
    }
    Ok(())
}

#[derive(Default)]
struct ParseState {
    books: Vec<BookSpan>,
    chapters: Vec<ChapterSpan>,
    current_book: Option<usize>,
    current_chapter: Option<usize>,
    physical_lines: usize,
}

impl ParseState {
    fn push_line(&mut self, line: &str, start: usize, after: usize) -> Result<()> {
        if let Some(number) = book_heading(line) {
            self.close_chapter(start)?;
            if let Some(previous) = self.current_book {
                if self.books[previous].chapter_count == 0 {
                    return Err(invalid("book has no explicit chapter heading"));
                }
                self.books[previous].end = start;
            }
            let expected = self.books.len() as u32 + 1;
            if number != expected {
                return Err(invalid("book numbers must be contiguous from one"));
            }
            let index = self.books.len();
            self.books.push(BookSpan {
                number,
                start,
                end: 0,
                first_chapter: self.chapters.len(),
                chapter_count: 0,
            });
            self.current_book = Some(index);
        } else if let Some(number) = chapter_heading(line) {
            let book_index = self
                .current_book
                .ok_or_else(|| invalid("chapter heading precedes first book heading"))?;
            self.close_chapter(start)?;
            let expected = self.books[book_index].chapter_count as u32 + 1;
            if number != expected {
                return Err(invalid(
                    "chapter numbers must restart at one within each book",
                ));
            }
            self.chapters.push(ChapterSpan {
                book: self.books[book_index].number,
                number,
                heading_start: start,
                body_start: after,
                end: 0,
            });
            self.books[book_index].chapter_count += 1;
            self.current_chapter = Some(self.chapters.len() - 1);
        }
        Ok(())
    }

    fn close_chapter(&mut self, end: usize) -> Result<()> {
        if let Some(index) = self.current_chapter.take() {
            if end <= self.chapters[index].body_start {
                return Err(invalid("chapter body is empty"));
            }
            self.chapters[index].end = end;
        }
        Ok(())
    }

    fn finish(mut self, source_len: usize) -> Result<Structure> {
        self.close_chapter(source_len)?;
        if let Some(index) = self.current_book {
            if self.books[index].chapter_count == 0 {
                return Err(invalid("last book has no explicit chapter heading"));
            }
            self.books[index].end = source_len;
        }
        let preamble_bytes = self.books.first().map_or(0, |book| book.start);
        let structure = Structure {
            books: self.books,
            chapters: self.chapters,
            physical_lines: self.physical_lines,
            preamble_bytes,
        };
        validate_structure_len(source_len, &structure)?;
        Ok(structure)
    }
}

fn validate_structure_len(source_len: usize, structure: &Structure) -> Result<()> {
    if structure.books.is_empty() || structure.chapters.is_empty() {
        return Err(invalid("no book/chapter structure found"));
    }
    let mut chapter_cursor = 0;
    for (book_index, book) in structure.books.iter().enumerate() {
        if book.number != book_index as u32 + 1
            || book.start >= book.end
            || book.end > source_len
            || book.first_chapter != chapter_cursor
            || book.chapter_count == 0
        {
            return Err(invalid("book range or chapter membership is invalid"));
        }
        let end = chapter_cursor + book.chapter_count;
        let chapters = structure
            .chapters
            .get(chapter_cursor..end)
            .ok_or_else(|| invalid("book chapter range is out of bounds"))?;
        for (number, chapter) in chapters.iter().enumerate() {
            if chapter.book != book.number
                || chapter.number != number as u32 + 1
                || chapter.heading_start < book.start
                || chapter.body_start <= chapter.heading_start
                || chapter.end <= chapter.body_start
                || chapter.end > book.end
            {
                return Err(invalid("chapter range or book binding is invalid"));
            }
        }
        chapter_cursor = end;
    }
    if chapter_cursor != structure.chapters.len()
        || structure
            .books
            .last()
            .is_some_and(|book| book.end != source_len)
    {
        return Err(invalid(
            "structure does not cover the complete book/chapter tail",
        ));
    }
    Ok(())
}

fn book_heading(line: &str) -> Option<u32> {
    let rest = line.trim().strip_prefix("Book ")?;
    let (number, title) = rest.split_once(':')?;
    if title.trim().is_empty() {
        return None;
    }
    number.trim().parse().ok()
}

fn chapter_heading(line: &str) -> Option<u32> {
    line.trim().strip_prefix("Chapter ")?.parse().ok()
}

fn trim_line_ending(raw: &str) -> &str {
    let without_lf = raw.strip_suffix('\n').unwrap_or(raw);
    without_lf.strip_suffix('\r').unwrap_or(without_lf)
}

#[cfg(test)]
mod tests {
    use super::{parse_memchr, parse_reference};

    #[test]
    fn reference_and_byte_scanners_agree_on_utf8_and_crlf() {
        let source = "Contents\r\nBook 1: First\r\nChapter 1\r\nCafé text.\r\nChapter 2\r\nSecond.\r\nBook 2: Second\r\nChapter 1\r\nFinal.";
        let reference = parse_reference(source).unwrap();
        let byte_scan = parse_memchr(source).unwrap();
        assert_eq!(reference, byte_scan);
        assert_eq!(reference.books.len(), 2);
        assert_eq!(reference.chapters.len(), 3);
        assert_eq!(
            &source[reference.chapters[0].body_start..reference.chapters[0].end],
            "Café text.\r\n"
        );
    }

    #[test]
    fn chapter_heading_prose_is_not_a_structural_header() {
        let source = "Book 1: First\nChapter 1\nThe chapter 11 discussion remains content.\n";
        let structure = parse_reference(source).unwrap();
        assert_eq!(structure.chapters.len(), 1);
        assert!(
            source[structure.chapters[0].body_start..structure.chapters[0].end]
                .contains("chapter 11 discussion")
        );
    }

    #[test]
    fn chapter_before_book_is_rejected() {
        assert!(parse_memchr("Chapter 1\nText\n").is_err());
    }
}
