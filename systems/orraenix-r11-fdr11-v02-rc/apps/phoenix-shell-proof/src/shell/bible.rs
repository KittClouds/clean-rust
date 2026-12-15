mod media;
mod view;

use super::{drawer::DrawerTab, PhoenixShell};
use gpui::{point, px, AppContext, Context, Entity, ScrollHandle, SharedString, Window};
use gpui_component::input::{InputEvent, InputState};
use hashbrown::HashMap;
use phoenix_app_core::appearances::AppearanceKey;
use phoenix_app_core::{BibleSuggestion, EditBibleFact, KernelCommand, PinBibleFact};
use phoenix_workspace::{
    BibleFact, BibleFields, BibleKind, BibleScope, DocumentLease, DocumentLeaseToken, EntryId,
    StoryBookId, StoryEvidenceResolution, MAX_BIBLE_QUOTE,
};
use std::{cell::RefCell, ops::Range, sync::Arc};

#[derive(Default)]
struct EvidenceCache {
    key: Option<(DocumentLeaseToken, Option<StoryBookId>, u64)>,
    facts: HashMap<u64, StoryEvidenceResolution>,
}

#[derive(Default)]
struct SuggestionCache {
    key: Option<(AppearanceKey, u64)>,
    rows: Arc<[BibleSuggestion]>,
}

pub(super) struct BiblePanel {
    media: media::EntityMediaPanel,
    active: bool,
    selected: Option<u64>,
    search: Entity<InputState>,
    key: Entity<InputState>,
    value: Entity<InputState>,
    composer: Option<Composer>,
    notice: Option<(bool, SharedString)>,
    remove_armed: Option<u64>,
    roster_limit: usize,
    fact_limit: usize,
    suggestion_limit: usize,
    evidence: RefCell<EvidenceCache>,
    suggestions: RefCell<SuggestionCache>,
    content_scroll: ScrollHandle,
}

const PAGE_SIZE: usize = 12;
const ROSTER_PAGE_SIZE: usize = 40;
const FACT_KEYS: [&str; 7] = [
    "Appearance",
    "Age",
    "Role",
    "Allegiance",
    "Status",
    "Location",
    "Power",
];

#[derive(Clone)]
struct Composer {
    document: EntryId,
    book: StoryBookId,
    expected: u64,
    source: DraftSource,
    kind: BibleKind,
    scope: BibleScope,
    supersedes: Option<u64>,
    show_history: bool,
}

#[derive(Clone)]
enum DraftSource {
    Pin {
        token: DocumentLeaseToken,
        editor_revision: u64,
        range: Range<usize>,
        quote: Arc<str>,
        from_suggestion: bool,
    },
    Edit {
        id: u64,
        revision: u64,
        quote: Arc<str>,
    },
}

impl BiblePanel {
    pub(super) fn new(window: &mut Window, cx: &mut Context<PhoenixShell>) -> Self {
        let search = cx.new(|cx| InputState::new(window, cx).placeholder("Find an entity"));
        let key = cx.new(|cx| InputState::new(window, cx).placeholder("Choose or type a key"));
        cx.subscribe(&search, |shell, _, event, cx| {
            if matches!(event, InputEvent::Change) {
                shell.bible.roster_limit = ROSTER_PAGE_SIZE;
                cx.notify();
            }
        })
        .detach();
        cx.subscribe(&key, |shell, _, event, cx| {
            if matches!(event, InputEvent::Change)
                && shell
                    .bible
                    .composer
                    .as_ref()
                    .is_some_and(|draft| draft.show_history)
            {
                cx.notify();
            }
        })
        .detach();
        Self {
            media: media::EntityMediaPanel::default(),
            active: false,
            selected: None,
            search,
            key,
            value: cx.new(|cx| {
                InputState::new(window, cx)
                    .multi_line(true)
                    .rows(2)
                    .placeholder("Write the assertion in your own words")
            }),
            composer: None,
            notice: None,
            remove_armed: None,
            roster_limit: ROSTER_PAGE_SIZE,
            fact_limit: PAGE_SIZE,
            suggestion_limit: PAGE_SIZE,
            evidence: RefCell::default(),
            suggestions: RefCell::default(),
            content_scroll: ScrollHandle::new(),
        }
    }

    fn select(&mut self, entity: u64) {
        if self.selected == Some(entity) {
            return;
        }
        self.selected = Some(entity);
        self.media.reset_selection();
        self.remove_armed = None;
        self.notice = None;
        self.fact_limit = PAGE_SIZE;
        self.suggestion_limit = PAGE_SIZE;
        if self
            .composer
            .as_ref()
            .is_some_and(|draft| matches!(draft.source, DraftSource::Edit { .. }))
        {
            self.composer = None;
        }
        if let Some(draft) = &mut self.composer {
            draft.supersedes = None;
        }
    }

    fn notice(
        &mut self,
        message: impl Into<SharedString>,
        error: bool,
        cx: &mut Context<PhoenixShell>,
    ) {
        self.notice = Some((error, message.into()));
        cx.notify();
    }

    fn evidence_status(
        &self,
        fact: &BibleFact,
        lease: &DocumentLease,
        book: Option<StoryBookId>,
        bible_revision: u64,
    ) -> StoryEvidenceResolution {
        let key = (lease.token(), book, bible_revision);
        let mut cache = self.evidence.borrow_mut();
        if cache.key != Some(key) {
            cache.facts.clear();
            cache.key = Some(key);
        }
        cache
            .facts
            .entry(fact.id)
            .or_insert_with(|| fact.resolve_evidence(book, lease))
            .clone()
    }
}

impl PhoenixShell {
    fn show_bible(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if !self.drawer_layout.is_open() {
            self.toggle_drawer(cx);
        }
        self.select_drawer_tab(DrawerTab::Story, window, cx);
        self.reveal_story_editor(window, cx);
        self.bible.active = true;
        cx.notify();
    }

    pub(super) fn open_entity_bible(
        &mut self,
        id: u64,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.bible.composer = None;
        self.bible
            .search
            .update(cx, |input, cx| input.set_value("", window, cx));
        self.bible.select(id);
        self.show_bible(window, cx);
    }

    pub(super) fn begin_bible_pin(
        &mut self,
        range: Range<usize>,
        editor_revision: u64,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.show_bible(window, cx);
        self.bible.composer = None;
        let Some(lease) = self.editor_lease.as_deref() else {
            self.bible
                .notice("Open a note before pinning evidence.", true, cx);
            return;
        };
        let editor = self.editor.read(cx);
        if self.editor_document != Some(lease.entry_id)
            || editor.document_revision() != editor_revision
        {
            self.bible.notice(
                "The editor selection changed. Select the evidence again.",
                true,
                cx,
            );
            return;
        }
        if range.len() > MAX_BIBLE_QUOTE {
            self.bible
                .notice("Select a shorter excerpt, up to 4,096 bytes.", true, cx);
            return;
        }
        let text = editor.host_document_text(cx);
        if !editor.is_dirty() && text != lease.content.as_ref() {
            self.bible.notice(
                "The rendered text differs from the saved source. Select evidence in source mode.",
                true,
                cx,
            );
            return;
        }
        let Some(quote) = text
            .get(range.clone())
            .filter(|quote| !quote.trim().is_empty())
        else {
            self.bible
                .notice("Select the source text to pin as evidence.", true, cx);
            return;
        };
        let source = DraftSource::Pin {
            token: lease.token(),
            editor_revision,
            range,
            quote: Arc::from(quote),
            from_suggestion: false,
        };
        self.open_bible_composer(lease.entry_id, source, "", "", window, cx);
    }

    fn open_bible_composer(
        &mut self,
        document: EntryId,
        source: DraftSource,
        key: &str,
        value: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let Some(snapshot) = self.kernel_snapshot() else {
            return;
        };
        let Some(book) = snapshot.workspace.story_book_for(document) else {
            return;
        };
        let bible = match snapshot.story_bible {
            Ok(bible) => bible,
            Err(error) => {
                self.bible.notice(error.to_string(), true, cx);
                return;
            }
        };
        let (kind, scope, supersedes) = match &source {
            DraftSource::Edit { id, .. } => {
                let Some(fact) = bible.fact(*id) else { return };
                (fact.fields.kind, fact.fields.scope, fact.supersedes)
            }
            DraftSource::Pin {
                from_suggestion: true,
                ..
            } => (BibleKind::AuthorNote, BibleScope::Book, None),
            DraftSource::Pin { .. } => (BibleKind::Established, BibleScope::Book, None),
        };
        self.bible.composer = Some(Composer {
            document,
            book,
            expected: bible.revision(),
            source,
            kind,
            scope,
            supersedes,
            show_history: false,
        });
        self.bible.notice = None;
        self.bible.remove_armed = None;
        self.bible.content_scroll.set_offset(point(px(0.), px(0.)));
        self.bible
            .key
            .update(cx, |input, cx| input.set_value(key.to_owned(), window, cx));
        self.bible.value.update(cx, |input, cx| {
            input.set_value(value.to_owned(), window, cx)
        });
        cx.notify();
    }

    fn begin_bible_edit(
        &mut self,
        document: EntryId,
        fact: &BibleFact,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.open_bible_composer(
            document,
            DraftSource::Edit {
                id: fact.id,
                revision: fact.revision,
                quote: Arc::from(fact.evidence.quote()),
            },
            &fact.fields.key,
            &fact.fields.value,
            window,
            cx,
        );
    }

    fn begin_bible_suggestion(
        &mut self,
        source_token: DocumentLeaseToken,
        range: Range<usize>,
        key: &str,
        value: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let Some(lease) = self
            .editor_lease
            .as_deref()
            .filter(|lease| lease.token() == source_token)
        else {
            self.bible.notice(
                "The saved source changed. Review the current suggestions.",
                true,
                cx,
            );
            return;
        };
        let editor = self.editor.read(cx);
        if editor.is_dirty() {
            self.bible.notice(
                "Save the note and review the current suggestions.",
                true,
                cx,
            );
            return;
        }
        let Some(quote) = lease.content.get(range.clone()) else {
            return;
        };
        let source = DraftSource::Pin {
            token: source_token,
            editor_revision: editor.document_revision(),
            range,
            quote: Arc::from(quote),
            from_suggestion: true,
        };
        self.open_bible_composer(source_token.entry_id, source, key, value, window, cx);
    }

    fn submit_bible(&mut self, cx: &mut Context<Self>) {
        let Some(draft) = self.bible.composer.clone() else {
            return;
        };
        let Some(snapshot) = self.kernel_snapshot() else {
            return;
        };
        let Some(lease) = self.editor_lease.as_deref() else {
            return;
        };
        if self.editor_document != Some(draft.document)
            || lease.entry_id != draft.document
            || snapshot.workspace.story_book_for(draft.document) != Some(draft.book)
        {
            self.bible.notice(
                "Open the original note and book to finish this draft.",
                true,
                cx,
            );
            return;
        }
        let fields = BibleFields {
            key: self.bible.key.read(cx).value().to_string(),
            value: self.bible.value.read(cx).value().to_string(),
            kind: draft.kind,
            scope: draft.scope,
        };
        if fields.key.trim().is_empty() || fields.value.trim().is_empty() {
            self.bible.notice("Enter a fact key and value.", true, cx);
            return;
        }
        let (command, success) = match draft.source {
            DraftSource::Pin {
                token,
                editor_revision,
                range,
                quote,
                from_suggestion,
            } => {
                let Some(entity_id) = self
                    .bible
                    .selected
                    .and_then(|id| snapshot.entity_registry.resolve_identity(id))
                else {
                    self.bible
                        .notice("Choose an entity to attach this fact to.", true, cx);
                    return;
                };
                let editor = self.editor.read(cx);
                if token != lease.token()
                    || editor_revision != editor.document_revision()
                    || (from_suggestion && editor.is_dirty())
                    || (!from_suggestion
                        && editor.host_document_text(cx).get(range.clone()) != Some(&quote))
                {
                    self.bible
                        .notice("The evidence changed. Select the passage again.", true, cx);
                    return;
                }
                if !self.commit_dirty_editor_before_selection(cx) {
                    self.bible.notice(
                        "The note could not be saved. The fact was kept as a draft.",
                        true,
                        cx,
                    );
                    return;
                }
                let Some(lease) = self.editor_lease.as_deref().filter(|lease| {
                    lease.entry_id == draft.document
                        && lease.content.get(range.clone()) == Some(&quote)
                }) else {
                    self.bible.notice(
                        "The saved note differs from this evidence. Select it again.",
                        true,
                        cx,
                    );
                    return;
                };
                if let Some(Composer {
                    source: DraftSource::Pin { token, .. },
                    ..
                }) = &mut self.bible.composer
                {
                    *token = lease.token();
                }
                (
                    KernelCommand::PinBibleFact(Box::new(PinBibleFact {
                        lease: lease.token(),
                        expected: draft.expected,
                        range,
                        entity_id,
                        fields,
                        supersedes: draft.supersedes,
                    })),
                    "Fact pinned",
                )
            }
            DraftSource::Edit { id, .. } => (
                KernelCommand::EditBibleFact(Box::new(EditBibleFact {
                    document: draft.document,
                    expected: draft.expected,
                    id,
                    fields,
                })),
                "Fact updated",
            ),
        };
        match self.kernel.execute(command) {
            Ok(_) => {
                self.bible.composer = None;
                self.bible.fact_limit = PAGE_SIZE;
                self.bible.notice(success, false, cx);
            }
            Err(error) => {
                if let Some(bible) = self
                    .kernel_snapshot()
                    .and_then(|snapshot| snapshot.story_bible.ok())
                {
                    if let Some(current) = &mut self.bible.composer {
                        let unchanged = match current.source {
                            DraftSource::Edit { id, revision, .. } => {
                                bible.fact(id).is_some_and(|fact| fact.revision == revision)
                            }
                            DraftSource::Pin { .. } => true,
                        };
                        if unchanged {
                            current.expected = bible.revision();
                        }
                    }
                }
                self.bible.notice(error.to_string(), true, cx);
            }
        }
    }

    fn remove_bible_fact(
        &mut self,
        document: EntryId,
        id: u64,
        expected: u64,
        cx: &mut Context<Self>,
    ) {
        if self.bible.remove_armed != Some(id) {
            self.bible.remove_armed = Some(id);
            cx.notify();
            return;
        }
        self.bible.remove_armed = None;
        match self.kernel.execute(KernelCommand::RemoveBibleFact {
            document,
            expected,
            id,
        }) {
            Ok(_) => self.bible.notice("Fact removed", false, cx),
            Err(error) => self.bible.notice(error.to_string(), true, cx),
        }
    }

    fn jump_to_bible_evidence(
        &mut self,
        fact: &BibleFact,
        window: &Window,
        cx: &mut Context<Self>,
    ) {
        let document = fact.evidence.document();
        let Some(snapshot) = self.kernel_snapshot() else {
            return;
        };
        if snapshot.workspace.story_book_for(document) != Some(fact.book) {
            self.bible.notice(
                "The source is outside this book. The original quote is preserved.",
                true,
                cx,
            );
            return;
        }
        if self.editor_document != Some(document) {
            self.select_entry(document, cx);
        }
        let Some(lease) = self
            .editor_lease
            .as_deref()
            .filter(|lease| lease.entry_id == document)
        else {
            self.bible
                .notice("Could not open the source note.", true, cx);
            return;
        };
        let resolution = fact.resolve_evidence(snapshot.workspace.story_book_for(document), lease);
        let range = match resolution {
            StoryEvidenceResolution::Exact(range) | StoryEvidenceResolution::Relocated(range) => {
                range
            }
            StoryEvidenceResolution::Ambiguous => {
                self.bible.notice(
                    "More than one source match. The original quote is preserved.",
                    true,
                    cx,
                );
                return;
            }
            _ => {
                self.bible.notice(
                    "The source could not be located. The original quote is preserved.",
                    true,
                    cx,
                );
                return;
            }
        };
        let range = range.start as u32..range.end as u32;
        let result = self.focus_saved_evidence(
            document.0,
            lease.revision.0,
            lease.content_hash.0,
            range,
            cx,
        );
        match result {
            Ok(()) => {
                self.reveal_story_editor(window, cx);
                self.bible.notice("Source shown in the editor", false, cx);
            }
            Err(error) => self.bible.notice(error, true, cx),
        }
    }
}

fn kind_label(kind: BibleKind) -> &'static str {
    match kind {
        BibleKind::Established => "Established",
        BibleKind::Belief => "Belief",
        BibleKind::Rumor => "Rumor",
        BibleKind::AuthorNote => "Author note",
    }
}

fn scope_label(scope: BibleScope) -> &'static str {
    match scope {
        BibleScope::Book => "Whole book",
        BibleScope::Passage => "This passage",
    }
}
