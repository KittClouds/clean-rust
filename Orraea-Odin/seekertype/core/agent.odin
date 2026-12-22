package seeker_core

// Provider-neutral agent document operations. The editor owns no model runtime: any
// local or remote provider produces the same typed op, which is validated against a
// captured anchor and applied as one undoable, provenance-tagged transaction.

import "core:crypto/hash"

AGENT_MAX_BLOCKS :: 64
AGENT_MAX_TEXT_BYTES :: 512 * 1024

Agent_Anchor :: struct {
	revision: u64,
	block_id: Block_Id,
	off:      int,
}

Agent_Block_Draft :: struct {
	kind:  Block_Kind,
	level: u8,
	text:  string, // inline Markdown
}

Agent_Op_Kind :: enum u8 {
	Insert_After,
	Adopt,
	Remove,
}

Agent_Op :: struct {
	kind:           Agent_Op_Kind,
	anchor:         Agent_Anchor,
	blocks:         []Agent_Block_Draft,
	invocation:     u64,
	model:          string,
	context_digest: [32]u8,
}

Agent_Error :: enum u8 {
	None,
	Stale_Anchor,
	Missing_Block,
	Bad_Offset,
	Empty_Payload,
	Missing_Model,
	Kind_Not_Allowed,
	Too_Many_Blocks,
	Payload_Too_Large,
	Unknown_Invocation,
}

Agent_Receipt :: struct {
	inserted:     [AGENT_MAX_BLOCKS]Block_Id,
	count:        int,
	new_revision: u64,
}

Agent_Record :: struct {
	invocation:     u64,
	model:          [64]u8,
	model_len:      int,
	context_digest: [32]u8,
}

Agent_State :: struct {
	records: [dynamic]Agent_Record,
	page:    Agent_Page,
}

agent_state_destroy :: proc(a: ^Agent_State) {
	delete(a.records)
	delete(a.page.shadow)
	delete(a.page.stream)
	delete(a.page.source)
}

editor_capture_anchor :: proc(ed: ^Editor) -> Agent_Anchor {
	p := ed.sel.head
	return Agent_Anchor{revision = ed.doc.revision, block_id = ed.doc.blocks[p.block].id, off = p.off}
}

// Digest of the text the agent was shown (the whole canonical document).
editor_context_digest :: proc(ed: ^Editor) -> (d: [32]u8) {
	md := editor_markdown(ed, context.temp_allocator)
	hash.hash_string_to_buffer(.SHA256, md, d[:])
	return
}

@(private)
agent_kind_allowed :: proc(k: Block_Kind) -> bool {
	#partial switch k {
	case .Paragraph, .Heading, .Quote, .Bullet, .Ordered, .Task, .Callout, .Code:
		return true
	}
	return false
}

editor_execute_agent_op :: proc(ed: ^Editor, op: Agent_Op) -> (rc: Agent_Receipt, err: Agent_Error) {
	switch op.kind {
	case .Insert_After:
		if op.anchor.revision != ed.doc.revision do return rc, .Stale_Anchor
		at := document_find_block(&ed.doc, op.anchor.block_id)
		if at < 0 do return rc, .Missing_Block
		b := &ed.doc.blocks[at]
		if op.anchor.off < 0 || op.anchor.off > len(b.text) || (op.anchor.off < len(b.text) && editor_text_is_continuation(b.text[op.anchor.off])) do return rc, .Bad_Offset
		if len(op.blocks) == 0 do return rc, .Empty_Payload
		if len(op.blocks) > AGENT_MAX_BLOCKS do return rc, .Too_Many_Blocks
		if len(op.model) == 0 || len(op.model) > 64 do return rc, .Missing_Model
		total := 0
		for d in op.blocks {
			if !agent_kind_allowed(d.kind) do return rc, .Kind_Not_Allowed
			total += len(d.text)
		}
		if total == 0 do return rc, .Empty_Payload
		if total > AGENT_MAX_TEXT_BYTES do return rc, .Payload_Too_Large

		edit_capture(ed, at, at + 1, .None)
		scratch: Inline_Scratch
		defer inline_scratch_destroy(&scratch)
		for d, k in op.blocks {
			nb := block_make(&ed.doc, d.kind)
			if d.kind == .Heading do nb.level = clamp(d.level, 1, 6)
			if d.kind == .Code do block_insert(&nb, 0, d.text, {}, 0)
			else do inline_parse_into(&ed.doc, &nb, d.text, &scratch)
			nb.invocation = op.invocation
			nb.disposition = .Provisional
			document_insert_block(&ed.doc, at + 1 + k, nb)
			rc.inserted[k] = nb.id
		}
		rc.count = len(op.blocks)
		rec := Agent_Record{invocation = op.invocation, context_digest = op.context_digest}
		rec.model_len = copy(rec.model[:], op.model)
		append(&ed.agent.records, rec)
		last := at + len(op.blocks)
		ed.sel = Selection{{last, len(ed.doc.blocks[last].text)}, {last, len(ed.doc.blocks[last].text)}}
		changed(ed)
		rc.new_revision = ed.doc.revision
		return rc, .None
	case .Adopt, .Remove:
		if op.invocation == 0 do return rc, .Unknown_Invocation
		rc.count = editor_agent_settle(ed, op.kind == .Adopt, op.invocation)
		if rc.count == 0 do return rc, .Unknown_Invocation
		rc.new_revision = ed.doc.revision
		return rc, .None
	}
	return rc, .None
}
