use rusqlite::Connection;

pub fn init_domain_schema(conn: &Connection) -> Result<(), rusqlite::Error> {
    conn.execute_batch(
        "
        CREATE TABLE IF NOT EXISTS notebook_entries (
            note_id TEXT PRIMARY KEY,
            domain TEXT NOT NULL,
            branch_id TEXT NOT NULL DEFAULT 'main',
            author_id TEXT NOT NULL,
            head_revision INTEGER NOT NULL,
            note_type TEXT NOT NULL,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            status TEXT NOT NULL,
            access_tier TEXT NOT NULL,
            authority TEXT NOT NULL,
            confidence TEXT,
            tags_json TEXT NOT NULL,
            pinned_campaign TEXT,
            checkpoint_json TEXT,
            edit_reason TEXT,
            observed_at_utc TEXT,
            valid_from_utc TEXT,
            valid_until_utc TEXT,
            recorded_at_utc TEXT NOT NULL,
            content_sha256 TEXT NOT NULL,
            created_at_utc TEXT NOT NULL,
            updated_at_utc TEXT NOT NULL,
            archived_at_utc TEXT,
            deleted_at_utc TEXT
        );

        CREATE INDEX IF NOT EXISTS idx_nb_entries_scope
            ON notebook_entries(domain, branch_id, author_id, access_tier, archived_at_utc, deleted_at_utc);
        CREATE INDEX IF NOT EXISTS idx_nb_entries_status
            ON notebook_entries(domain, note_type, status, updated_at_utc);

        CREATE TABLE IF NOT EXISTS notebook_revisions (
            note_id TEXT NOT NULL,
            revision INTEGER NOT NULL,
            branch_id TEXT NOT NULL,
            author_id TEXT NOT NULL,
            note_type TEXT NOT NULL,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            status TEXT NOT NULL,
            access_tier TEXT NOT NULL,
            authority TEXT NOT NULL,
            confidence TEXT,
            tags_json TEXT NOT NULL,
            checkpoint_json TEXT,
            edit_reason TEXT,
            observed_at_utc TEXT,
            valid_from_utc TEXT,
            valid_until_utc TEXT,
            recorded_at_utc TEXT NOT NULL,
            content_sha256 TEXT NOT NULL,
            author_connection_id TEXT NOT NULL,
            idempotency_key TEXT,
            PRIMARY KEY (note_id, revision)
        );

        CREATE UNIQUE INDEX IF NOT EXISTS idx_nb_rev_idem
            ON notebook_revisions(author_connection_id, idempotency_key)
            WHERE idempotency_key IS NOT NULL;
        CREATE INDEX IF NOT EXISTS idx_nb_rev_recorded
            ON notebook_revisions(note_id, recorded_at_utc);

        CREATE VIRTUAL TABLE IF NOT EXISTS notebook_fts USING fts5(
            note_id UNINDEXED,
            domain UNINDEXED,
            title,
            body,
            tags,
            tokenize='porter unicode61'
        );

        CREATE TABLE IF NOT EXISTS notebook_links (
            link_id TEXT PRIMARY KEY,
            domain TEXT NOT NULL,
            source_ref TEXT NOT NULL,
            target_ref TEXT NOT NULL,
            relation TEXT NOT NULL,
            author_id TEXT NOT NULL,
            note_excerpt TEXT,
            resolution_status TEXT NOT NULL,
            target_sha256 TEXT,
            created_at_utc TEXT NOT NULL,
            deleted_at_utc TEXT
        );

        CREATE INDEX IF NOT EXISTS idx_nb_links_src ON notebook_links(source_ref, deleted_at_utc);
        CREATE INDEX IF NOT EXISTS idx_nb_links_dst ON notebook_links(target_ref, deleted_at_utc);

        CREATE TABLE IF NOT EXISTS notebook_annotations (
            annotation_id TEXT PRIMARY KEY,
            target_note_id TEXT NOT NULL,
            target_revision INTEGER NOT NULL,
            author_id TEXT NOT NULL,
            relation TEXT NOT NULL,
            body TEXT NOT NULL,
            content_sha256 TEXT NOT NULL,
            created_at_utc TEXT NOT NULL,
            deleted_at_utc TEXT
        );

        CREATE INDEX IF NOT EXISTS idx_nb_ann_target ON notebook_annotations(target_note_id, deleted_at_utc);

        CREATE TABLE IF NOT EXISTS notebook_feedback (
            feedback_id TEXT PRIMARY KEY,
            note_id TEXT NOT NULL,
            note_revision INTEGER NOT NULL,
            reviewer_agent_id TEXT NOT NULL,
            verdict TEXT NOT NULL,
            context_query TEXT,
            comment TEXT,
            created_at_utc TEXT NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_nb_fb_note ON notebook_feedback(note_id);

        CREATE TABLE IF NOT EXISTS temporal_events (
            event_id TEXT PRIMARY KEY,
            domain TEXT NOT NULL,
            branch_id TEXT NOT NULL DEFAULT 'main',
            author_id TEXT NOT NULL,
            revision INTEGER NOT NULL,
            lane TEXT NOT NULL,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            event_kind TEXT NOT NULL,
            event_state TEXT NOT NULL,
            access_tier TEXT NOT NULL,
            authority TEXT NOT NULL,
            calendar_system TEXT NOT NULL,
            date_precision TEXT NOT NULL,
            date_label TEXT,
            observed_at_utc TEXT,
            valid_from_utc TEXT,
            valid_until_utc TEXT,
            scheduled_at_utc TEXT,
            completed_at_utc TEXT,
            recorded_at_utc TEXT NOT NULL,
            chapter_ordinal INTEGER,
            linked_note_id TEXT,
            depends_on_event_id TEXT,
            temporal_relation TEXT,
            content_sha256 TEXT NOT NULL,
            deleted_at_utc TEXT
        );

        CREATE INDEX IF NOT EXISTS idx_temp_events_domain
            ON temporal_events(domain, branch_id, lane, chapter_ordinal, deleted_at_utc);

        CREATE TABLE IF NOT EXISTS epistemic_assertions (
            assertion_id TEXT PRIMARY KEY,
            domain TEXT NOT NULL,
            branch_id TEXT NOT NULL DEFAULT 'main',
            author_id TEXT NOT NULL,
            revision INTEGER NOT NULL,
            subject_ref TEXT NOT NULL,
            claim_text TEXT NOT NULL,
            epistemic_layer TEXT NOT NULL,
            knowledge_holder_ref TEXT,
            epistemic_stance TEXT NOT NULL,
            objectively_true_in_branch INTEGER,
            disclosed_to_reader_chapter INTEGER,
            access_tier TEXT NOT NULL,
            authority TEXT NOT NULL,
            chapter_ordinal INTEGER,
            valid_from_chapter INTEGER,
            valid_until_chapter INTEGER,
            observed_at_utc TEXT,
            recorded_at_utc TEXT NOT NULL,
            provenance_ref TEXT,
            content_sha256 TEXT NOT NULL,
            deleted_at_utc TEXT
        );

        CREATE INDEX IF NOT EXISTS idx_epi_subject
            ON epistemic_assertions(domain, branch_id, subject_ref, epistemic_layer, knowledge_holder_ref, deleted_at_utc);

        CREATE TABLE IF NOT EXISTS foxglove_entity_profiles (
            entity_id TEXT PRIMARY KEY,
            domain TEXT NOT NULL,
            branch_id TEXT NOT NULL DEFAULT 'main',
            author_id TEXT NOT NULL,
            canonical_name TEXT NOT NULL,
            entity_kind TEXT NOT NULL,
            aliases_json TEXT NOT NULL,
            titles_json TEXT NOT NULL,
            ancestry TEXT,
            appearance_summary TEXT,
            access_tier TEXT NOT NULL DEFAULT 'domain_shared',
            authority TEXT NOT NULL,
            applicable_from_chapter INTEGER,
            updated_at_utc TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS foxglove_assets (
            asset_id TEXT PRIMARY KEY,
            domain TEXT NOT NULL,
            entity_id TEXT,
            asset_kind TEXT NOT NULL,
            title TEXT NOT NULL,
            rel_path TEXT NOT NULL,
            sha256 TEXT NOT NULL,
            origin_source TEXT NOT NULL,
            applicable_period TEXT,
            applicable_from_chapter INTEGER,
            applicable_until_chapter INTEGER,
            approval_status TEXT NOT NULL,
            approved_by TEXT,
            author_id TEXT NOT NULL,
            access_tier TEXT NOT NULL DEFAULT 'domain_shared',
            created_at_utc TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS foxglove_spatial_nodes (
            location_id TEXT PRIMARY KEY,
            domain TEXT NOT NULL,
            branch_id TEXT NOT NULL DEFAULT 'main',
            name TEXT NOT NULL,
            location_kind TEXT NOT NULL,
            parent_location_id TEXT,
            coord_system TEXT NOT NULL,
            coords_json TEXT,
            precision TEXT NOT NULL,
            jurisdiction_holder TEXT,
            discovered_by_json TEXT NOT NULL,
            applicable_from_chapter INTEGER,
            applicable_until_chapter INTEGER,
            access_tier TEXT NOT NULL DEFAULT 'domain_shared',
            authority TEXT NOT NULL,
            author_id TEXT NOT NULL,
            updated_at_utc TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS foxglove_mythography (
            source_id TEXT PRIMARY KEY,
            domain TEXT NOT NULL,
            work_title TEXT NOT NULL,
            source_author TEXT,
            edition TEXT,
            excerpt TEXT NOT NULL,
            source_classification TEXT NOT NULL,
            fictional_links_json TEXT NOT NULL,
            author_id TEXT NOT NULL,
            content_sha256 TEXT NOT NULL,
            created_at_utc TEXT NOT NULL
        );

        CREATE VIRTUAL TABLE IF NOT EXISTS mythography_fts USING fts5(
            source_id UNINDEXED,
            work_title,
            excerpt,
            tokenize='porter unicode61'
        );

        CREATE TABLE IF NOT EXISTS notebook_revocations (
            record_id TEXT PRIMARY KEY,
            sha256 TEXT,
            reason TEXT NOT NULL,
            revoked_by TEXT NOT NULL,
            revoked_at_utc TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS lab_messages (
            sequence INTEGER PRIMARY KEY AUTOINCREMENT,
            message_id TEXT NOT NULL UNIQUE,
            domain TEXT NOT NULL DEFAULT 'kinetic_kammi',
            channel TEXT NOT NULL,
            thread_id TEXT NOT NULL,
            parent_message_id TEXT,
            sender_agent_id TEXT NOT NULL,
            sender_connection_id TEXT NOT NULL,
            recipient_agent_id TEXT,
            message_kind TEXT NOT NULL,
            review_verdict TEXT,
            subject TEXT,
            body TEXT NOT NULL,
            attached_refs_json TEXT NOT NULL,
            idempotency_key TEXT,
            content_sha256 TEXT NOT NULL,
            created_at_utc TEXT NOT NULL,
            deleted_at_utc TEXT
        );

        CREATE UNIQUE INDEX IF NOT EXISTS idx_lab_msg_idem
            ON lab_messages(sender_connection_id, idempotency_key)
            WHERE idempotency_key IS NOT NULL;
        CREATE INDEX IF NOT EXISTS idx_lab_msg_thread
            ON lab_messages(domain, thread_id, sequence);
        CREATE INDEX IF NOT EXISTS idx_lab_msg_inbox
            ON lab_messages(domain, recipient_agent_id, sequence);

        CREATE VIRTUAL TABLE IF NOT EXISTS lab_messages_fts USING fts5(
            message_id UNINDEXED,
            domain UNINDEXED,
            channel UNINDEXED,
            subject,
            body,
            tokenize='porter unicode61'
        );

        CREATE TABLE IF NOT EXISTS lab_read_cursors (
            domain TEXT NOT NULL,
            agent_id TEXT NOT NULL,
            channel TEXT NOT NULL DEFAULT '*',
            last_read_sequence INTEGER NOT NULL DEFAULT 0,
            updated_at_utc TEXT NOT NULL,
            PRIMARY KEY (domain, agent_id, channel)
        );
        ",
    )?;
    Ok(())
}

pub fn init_gallery_schema(conn: &Connection) -> Result<(), rusqlite::Error> {
    conn.execute_batch(
        "
        CREATE TABLE IF NOT EXISTS connecting_gallery_links (
            gallery_link_id TEXT PRIMARY KEY,
            source_domain TEXT NOT NULL,
            source_ref TEXT NOT NULL,
            target_domain TEXT NOT NULL,
            target_ref TEXT NOT NULL,
            relation TEXT NOT NULL,
            rationale TEXT NOT NULL,
            author_id TEXT NOT NULL,
            created_at_utc TEXT NOT NULL,
            deleted_at_utc TEXT
        );

        CREATE INDEX IF NOT EXISTS idx_gallery_src
            ON connecting_gallery_links(source_domain, source_ref, deleted_at_utc);
        CREATE INDEX IF NOT EXISTS idx_gallery_dst
            ON connecting_gallery_links(target_domain, target_ref, deleted_at_utc);
        ",
    )?;
    Ok(())
}
