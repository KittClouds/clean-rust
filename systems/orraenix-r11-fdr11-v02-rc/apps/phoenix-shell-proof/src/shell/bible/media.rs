use super::{DrawerTab, PhoenixShell};
use gpui::{
    div, img, prelude::*, px, rgb, AnyElement, Context, ObjectFit, PathPromptOptions, StyledImage,
    Window,
};
use gpui_component::{
    button::{Button, ButtonVariants},
    scroll::ScrollableElement,
    Sizable, StyledExt,
};
use phoenix_workspace::{
    BibleKind, BibleScope, EntityMedia, EntityPortrait, EntityVoice, MediaChange, StoryBookId,
};
use std::{cell::RefCell, path::PathBuf};

#[derive(Default)]
pub(super) struct EntityMediaPanel {
    ledger: RefCell<Option<Result<EntityMedia, String>>>,
    catalog: Option<Vec<(String, EntityVoice)>>,
    show_catalog: bool,
    open_portrait: Option<(MediaTarget, [u8; 32], PathBuf)>,
}

impl EntityMediaPanel {
    pub(super) fn reset_selection(&mut self) {
        self.show_catalog = false;
        self.open_portrait = None;
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
struct MediaTarget {
    book: StoryBookId,
    entity: u64,
}

const PANEL: u32 = 0x151b1a;
const TEXT: u32 = 0xe8efeb;
const MUTED: u32 = 0x9aaba5;
const ACCENT: u32 = 0x72d6b3;

fn action(id: &'static str, label: &'static str) -> Button {
    Button::new(id).label(label).small().ghost()
}

impl PhoenixShell {
    pub(super) fn render_entity_media(
        &self,
        snapshot: &phoenix_app_core::KernelSnapshot,
        book: StoryBookId,
        entity: u64,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let target = MediaTarget { book, entity };
        let state = &self.bible.media;
        let mut ledger = state.ledger.borrow_mut();
        let data = ledger.get_or_insert_with(|| {
            EntityMedia::load(self.kernel.workspace_path()).map_err(|error| error.to_string())
        });
        let data = match data {
            Ok(data) => data,
            Err(error) => {
                return div()
                    .mt_2()
                    .text_sm()
                    .child(error.clone())
                    .into_any_element()
            }
        };
        let registry = &snapshot.entity_registry;
        let voice = data.voice(book, entity, registry);
        let voice_label = match voice {
            None => "Book narrator".to_owned(),
            Some(voice) => match &state.catalog {
                None => "Voice linked".to_owned(),
                Some(options) => options
                    .iter()
                    .find(|(_, choice)| *choice == voice)
                    .map_or_else(
                        || "Voice unavailable · narrator fallback".to_owned(),
                        |(name, _)| name.clone(),
                    ),
            },
        };
        let portrait = data.portrait(book, entity, registry);
        let image = portrait.and_then(|portrait| {
            state
                .open_portrait
                .as_ref()
                .filter(|(saved, hash, _)| *saved == target && *hash == portrait.hash)
        });
        let mut card = div()
            .mt_3()
            .p_3()
            .rounded_md()
            .bg(rgb(PANEL))
            .flex()
            .flex_col()
            .gap_2()
            .child(
                div()
                    .text_sm()
                    .font_semibold()
                    .text_color(rgb(ACCENT))
                    .child("Voice & portrait"),
            );
        card = card.child(
            div()
                .flex()
                .flex_wrap()
                .items_center()
                .gap_2()
                .child(div().text_sm().text_color(rgb(TEXT)).child(voice_label))
                .child(
                    action(
                        "bible-choose-voice",
                        if state.show_catalog {
                            "Hide voices"
                        } else {
                            "Choose voice"
                        },
                    )
                    .on_click(cx.listener(|this, _, _, cx| this.toggle_entity_voice_catalog(cx))),
                )
                .when(voice.is_some(), |v| {
                    v.child(
                        action("bible-clear-voice", "Use narrator").on_click(cx.listener(
                            move |this, _, _, cx| {
                                this.save_entity_media(target, MediaChange::Voice(None), cx)
                            },
                        )),
                    )
                }),
        );
        if let Some(catalog) = state.catalog.as_ref().filter(|_| state.show_catalog) {
            card = card.child(
                div()
                    .id("bible-entity-voices")
                    .max_h(px(128.))
                    .overflow_y_scrollbar()
                    .flex()
                    .flex_col()
                    .gap_1()
                    .children(catalog.iter().enumerate().map(|(i, (name, choice))| {
                        let choice = *choice;
                        Button::new(("bible-voice", i as u32))
                            .small()
                            .label(if voice == Some(choice) {
                                format!("✓ {name}")
                            } else {
                                name.clone()
                            })
                            .ghost()
                            .on_click(cx.listener(move |this, _, _, cx| {
                                this.save_entity_media(
                                    target,
                                    MediaChange::Voice(Some(choice)),
                                    cx,
                                );
                            }))
                    })),
            );
        }
        let mut actions = div()
            .flex()
            .flex_wrap()
            .items_center()
            .gap_2()
            .child(action("bible-import-portrait", "Import PNG").on_click(
                cx.listener(move |this, _, _, cx| this.choose_entity_portrait(target, cx)),
            ))
            .child(
                action("bible-prepare-portrait", "Prepare portrait").on_click(cx.listener(
                    move |this, _, window, cx| this.prepare_entity_portrait(target, window, cx),
                )),
            );
        if self.images.result.is_some() {
            actions = actions.child(action("bible-use-image", "Use latest image").on_click(
                cx.listener(move |this, _, _, cx| {
                    if let Some(image) = &this.images.result {
                        let path = image.path.clone();
                        this.import_entity_portrait(target, path, cx);
                    }
                }),
            ));
        }
        if let Some(portrait) = portrait {
            let portrait = portrait.clone();
            actions =
                actions
                    .child(
                        action(
                            "bible-open-portrait",
                            if image.is_some() {
                                "Hide portrait"
                            } else {
                                "Open portrait"
                            },
                        )
                        .on_click(cx.listener(move |this, _, _, cx| {
                            if this
                                .bible
                                .media
                                .open_portrait
                                .as_ref()
                                .is_some_and(|(saved, _, _)| *saved == target)
                            {
                                this.bible.media.open_portrait = None;
                                cx.notify();
                            } else {
                                this.open_entity_portrait(target, portrait.clone(), cx);
                            }
                        })),
                    )
                    .child(action("bible-clear-portrait", "Unlink portrait").on_click(
                        cx.listener(move |this, _, _, cx| {
                            this.save_entity_media(target, MediaChange::Portrait(None), cx)
                        }),
                    ));
        }
        card = card.child(actions);
        if let Some(portrait) = portrait {
            card = card.child(div().text_xs().text_color(rgb(MUTED)).child(format!(
                "{} × {} · {}",
                portrait.width,
                portrait.height,
                if portrait.generation_receipt.is_some() {
                    "Generation receipt saved"
                } else {
                    "Imported PNG"
                }
            )));
        }
        if let Some((_, _, path)) = image {
            card = card.child(
                img(path.clone())
                    .object_fit(ObjectFit::Contain)
                    .w_full()
                    .h(px(200.)),
            );
        }
        card.into_any_element()
    }

    fn toggle_entity_voice_catalog(&mut self, cx: &mut Context<Self>) {
        self.bible.media.show_catalog = !self.bible.media.show_catalog;
        if self.bible.media.show_catalog {
            match crate::shell::reader::entity_voice_catalog(self.kernel.workspace_path()) {
                Ok(options) => self.bible.media.catalog = Some(options),
                Err(error) => {
                    self.bible.media.show_catalog = false;
                    self.bible.notice(error.to_string(), true, cx);
                }
            }
        }
        cx.notify();
    }

    fn save_entity_media(
        &mut self,
        target: MediaTarget,
        change: MediaChange,
        cx: &mut Context<Self>,
    ) {
        let Some(snapshot) = self.kernel_snapshot() else {
            return;
        };
        let book = self
            .editor_document
            .and_then(|id| snapshot.workspace.story_book_for(id));
        if book != Some(target.book) {
            self.bible
                .notice("Open the original book to save this link.", true, cx);
            return;
        }
        match EntityMedia::update_owned(
            self.kernel.workspace_writer(),
            target.book,
            target.entity,
            &snapshot.entity_registry,
            change,
        ) {
            Ok(ledger) => {
                self.bible.media.ledger.replace(Some(Ok(ledger)));
                self.bible.media.reset_selection();
                self.bible.notice("Saved to this book.", false, cx);
            }
            Err(error) => self.bible.notice(error.to_string(), true, cx),
        }
    }

    fn choose_entity_portrait(&mut self, target: MediaTarget, cx: &mut Context<Self>) {
        let prompt = cx.prompt_for_paths(PathPromptOptions {
            files: true,
            directories: false,
            multiple: false,
            prompt: Some("Choose a PNG portrait".into()),
        });
        cx.spawn(async move |shell, cx| {
            let chosen = prompt.await;
            let _ = shell.update(cx, |this, cx| match chosen {
                Ok(Ok(Some(paths))) => {
                    if let Some(path) = paths.into_iter().next() {
                        this.import_entity_portrait(target, path, cx);
                    }
                }
                Ok(Ok(None)) => {}
                _ => this
                    .bible
                    .notice("Could not open the portrait picker.", true, cx),
            });
        })
        .detach();
    }

    fn import_entity_portrait(
        &mut self,
        target: MediaTarget,
        path: PathBuf,
        cx: &mut Context<Self>,
    ) {
        let owner = self.kernel.workspace_writer_handle();
        cx.spawn(async move |shell, cx| {
            let result = cx
                .background_executor()
                .spawn(async move {
                    let receipt_path = path.with_extension("json");
                    let receipt = std::fs::metadata(&receipt_path)
                        .ok()
                        .filter(|metadata| metadata.len() <= 128 * 1024)
                        .and_then(|_| std::fs::read(receipt_path).ok())
                        .and_then(|bytes| serde_json::from_slice::<serde_json::Value>(&bytes).ok())
                        .filter(|value| {
                            value["contract"].as_str() == Some(phoenix_image_gen::RECEIPT_CONTRACT)
                        });
                    EntityPortrait::import_owned(&owner, &path, receipt)
                })
                .await;
            let _ = shell.update(cx, |this, cx| match result {
                Ok(portrait) => {
                    this.save_entity_media(target, MediaChange::Portrait(Some(portrait)), cx)
                }
                Err(error) => this.bible.notice(error.to_string(), true, cx),
            });
        })
        .detach();
    }

    fn open_entity_portrait(
        &mut self,
        target: MediaTarget,
        portrait: EntityPortrait,
        cx: &mut Context<Self>,
    ) {
        let workspace = self.kernel.workspace_path().to_path_buf();
        let hash = portrait.hash;
        cx.spawn(async move |shell, cx| {
            let opened = cx
                .background_executor()
                .spawn(async move { portrait.open(&workspace) })
                .await;
            let _ = shell.update(cx, |this, cx| match opened {
                Ok(path) => {
                    this.bible.media.open_portrait = Some((target, hash, path));
                    cx.notify();
                }
                Err(error) => this.bible.notice(error.to_string(), true, cx),
            });
        })
        .detach();
    }

    fn prepare_entity_portrait(
        &mut self,
        target: MediaTarget,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let Some(snapshot) = self.kernel_snapshot() else {
            return;
        };
        let Some(entity) = snapshot
            .entity_registry
            .entities()
            .iter()
            .find(|entity| entity.id == target.entity)
        else {
            return;
        };
        let Ok(bible) = &snapshot.story_bible else {
            return;
        };
        let facts: Vec<_> = bible
            .facts_for(target.book, target.entity, &snapshot.entity_registry)
            .collect();
        let superseded: hashbrown::HashSet<_> =
            facts.iter().filter_map(|fact| fact.supersedes).collect();
        let appearances: Vec<_> = facts
            .iter()
            .filter(|fact| {
                fact.fields.key.eq_ignore_ascii_case("appearance")
                    && fact.fields.kind == BibleKind::Established
                    && fact.fields.scope == BibleScope::Book
                    && !superseded.contains(&fact.id)
            })
            .map(|fact| fact.fields.value.chars().take(600).collect::<String>())
            .take(3)
            .collect();
        if appearances.is_empty() {
            self.bible.notice(
                "Pin an established book-level Appearance fact to prepare a portrait.",
                true,
                cx,
            );
            return;
        }
        let prompt = format!(
            "Character portrait of {}. {}. Single subject, neutral background.",
            entity.label,
            appearances.join(". ")
        );
        self.images
            .prompt
            .update(cx, |input, cx| input.set_value(prompt, window, cx));
        self.select_drawer_tab(DrawerTab::Images, window, cx);
        cx.notify();
    }
}
