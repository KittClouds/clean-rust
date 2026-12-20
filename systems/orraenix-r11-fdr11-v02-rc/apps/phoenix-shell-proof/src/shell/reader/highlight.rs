use super::super::PhoenixShell;
use super::Command;
use gpui::Context;
use velotype::SemanticHighlight;

impl PhoenixShell {
    pub(crate) fn invalidate_reader_document(&mut self, cx: &mut Context<Self>) {
        self.reader.selection_request = self.reader.selection_request.wrapping_add(1);
        self.reader.pending_listen = false;
        if self.reader.lease.take().is_some() {
            if let Some(bridge) = &self.reader.bridge {
                bridge.send(Command::Stop);
            }
            self.reader.status.message = "Text changed — save to continue.".into();
            self.reader.status.phase = super::worker::presentation::Phase::Changed;
        }
        self.reader.painted = None;
        self.editor
            .update(cx, |editor, cx| editor.clear_narration_highlights(cx));
        self.sync_reader_glow();
    }

    /// Sends the spoken segment to the atlas (4B) or active ORRÆNIX Research Graph.
    /// In Story Atlas mode, glow runs only when the Reader's saved revision matches
    /// the verified graph; in Research Graph mode, spoken text & entities match live
    /// research graph nodes directly.
    pub(in crate::shell) fn sync_reader_glow(&mut self) {
        use super::worker::presentation::Phase;
        let s = &self.reader.status;
        let speaking = self.reader.open
            && !s.finished
            && s.segments > 0
            && !s.source_ranges.is_empty()
            && matches!(s.phase, Phase::Playing | Phase::Paused);
        let lease = self.reader.lease.as_ref().filter(|_| speaking);
        if self.kammi.graph_view_research {
            self.reader.glow_stale = false;
            let follow = self.reader.glow_follow;
            let research_match = lease.and_then(|lease| {
                let data = self.kammi.research_graph.as_ref()?;
                let mut spoken_lower = String::new();
                for r in s.source_ranges.iter() {
                    if let Some(slice) = lease.content.get(r.start as usize..r.end as usize) {
                        spoken_lower.push_str(&slice.to_ascii_lowercase());
                        spoken_lower.push(' ');
                    }
                }
                if spoken_lower.trim().is_empty() {
                    return None;
                }
                let mut matched: Vec<u64> = Vec::new();
                // Match Research Graph nodes whose title or local_id appears in the spoken segment,
                // or whose tokens overlap meaningfully with entities anchored in the spoken ranges.
                let anchored_terms: Vec<String> = self
                    .kernel_snapshot()
                    .and_then(|ks| {
                        let anchors = ks.document_anchors?;
                        let reg = ks.entity_registry;
                        let mut terms = Vec::new();
                        for a in anchors.anchors() {
                            if s.source_ranges
                                .iter()
                                .any(|r| a.start < r.end && a.end > r.start)
                            {
                                if let Some(ent) = reg.entities().get(a.entity_slot as usize) {
                                    let low = ent.label.trim().to_ascii_lowercase();
                                    if low.len() >= 3 {
                                        terms.push(low);
                                    }
                                }
                            }
                        }
                        Some(terms)
                    })
                    .unwrap_or_default();
                for node in &data.nodes {
                    let title = node.title.trim().to_ascii_lowercase();
                    let local = node.local_id.trim().to_ascii_lowercase();
                    let direct_hit = (title.len() >= 4 && spoken_lower.contains(&title))
                        || (local.len() >= 4 && spoken_lower.contains(&local));
                    let entity_hit = anchored_terms.iter().any(|t| {
                        title.contains(t.as_str())
                            || local.contains(t.as_str())
                            || node.summary.to_ascii_lowercase().contains(t.as_str())
                    });
                    if direct_hit || entity_hit {
                        matched.push(node.id);
                    }
                }
                matched.sort_unstable();
                matched.dedup();
                let binding = crate::graph_window::ReaderGlowBinding {
                    generation: phoenix_scene_contract::GraphGeneration(0),
                    document: lease.entry_id.0,
                    revision: lease.revision.0,
                    content_hash: lease.content_hash.0,
                };
                Some((binding, std::sync::Arc::<[u64]>::from(matched)))
            });
            let key = research_match
                .as_ref()
                .map(|(binding, _)| (*binding, s.segment, s.playing, follow));
            if key == self.reader.glow_sent {
                return;
            }
            let request = research_match.map(|(binding, members)| {
                crate::graph_window::ReaderGlowRequest {
                    binding,
                    segment: s.segment,
                    ranges: s
                        .source_ranges
                        .iter()
                        .map(|range| (range.start, range.end))
                        .collect(),
                    research_members: Some(members),
                    playing: s.playing,
                    follow,
                    observed_at: std::time::Instant::now(),
                }
            });
            let sent = self
                .graph
                .borrow()
                .as_ref()
                .map(|graph| graph.reader_glow(request));
            if matches!(sent, Some(Ok(()))) {
                self.reader.glow_sent = key;
            }
            return;
        }
        let (binding, currency) = lease.map_or((None, None), |lease| {
            let snapshot = self.kernel_snapshot();
            let graph = snapshot.as_ref().and_then(|snapshot| {
                let header = snapshot.graph_generation_v2.as_ref()?.header();
                Some((
                    header.native_document_id,
                    header.document_revision,
                    header.content_hash,
                ))
            });
            let document = (lease.entry_id.0, lease.revision.0, lease.content_hash.0);
            let currency = crate::shell::graph_toolbar::classify_currency(graph, Some(document));
            let binding = snapshot
                .and_then(|s| s.resident_scene)
                .map(|scene| crate::graph_window::ReaderGlowBinding {
                    generation: scene.generation(),
                    document: document.0,
                    revision: document.1,
                    content_hash: document.2,
                })
                .filter(|_| {
                    matches!(
                        currency,
                        crate::shell::graph_toolbar::GraphCurrency::Current { .. }
                    )
                });
            (binding, Some(currency))
        });
        self.reader.glow_stale = currency.is_some_and(|c| c.reader_glow_behind());
        let follow = self.reader.glow_follow;
        let key = binding.map(|binding| (binding, s.segment, s.playing, follow));
        if key == self.reader.glow_sent {
            return;
        }
        let request = binding.map(|binding| crate::graph_window::ReaderGlowRequest {
            binding,
            segment: s.segment,
            ranges: s
                .source_ranges
                .iter()
                .map(|range| (range.start, range.end))
                .collect(),
            research_members: None,
            playing: s.playing,
            follow,
            observed_at: std::time::Instant::now(),
        });
        let sent = self
            .graph
            .borrow()
            .as_ref()
            .map(|graph| graph.reader_glow(request));
        if matches!(sent, Some(Ok(()))) {
            self.reader.glow_sent = key;
        }
    }

    pub(super) fn refresh_reader_highlight(&mut self, cx: &mut Context<Self>) {
        self.sync_reader_glow();
        // Story Follow Reader (4C) uses the same currency gate as the glow.
        let spoken = self
            .reader
            .glow_sent
            .and(self.reader.status.source_ranges.first())
            .map(|range| range.start);
        self.sync_story_follow(spoken, cx);
        if self.reader.selection_mode {
            return;
        }
        let Some(lease) = self.reader.lease.clone() else {
            return;
        };
        let matches = self
            .active_reader_lease()
            .is_some_and(|current| current.token() == lease.token())
            && self.editor.read(cx).document_revision() == self.reader.editor_revision;
        if !matches {
            self.invalidate_reader_document(cx);
            return;
        }
        let s = &self.reader.status;
        if !s.playing || s.finished {
            if self.reader.painted.take().is_some() {
                self.editor
                    .update(cx, |editor, cx| editor.clear_narration_highlights(cx));
            }
            return;
        }
        if self.reader.painted == Some(s.segment) {
            return;
        }
        let spans = s
            .source_ranges
            .iter()
            .map(|r| {
                SemanticHighlight::new(
                    r.start as usize..r.end as usize,
                    [0.20, 0.70, 0.65, 1.0],
                    [0.20, 0.70, 0.65, 1.0],
                )
            })
            .collect();
        let revision = self.reader.editor_revision;
        let result = self.editor.update(cx, |editor, cx| {
            editor.project_narration_highlights(1, revision, &lease.content, spans, cx)
        });
        match result {
            Ok(_) => self.reader.painted = Some(s.segment),
            Err(_) => self.invalidate_reader_document(cx),
        }
    }
}
