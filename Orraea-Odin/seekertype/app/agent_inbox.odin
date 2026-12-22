package main

// Agent inbox: a local, file-based transport for agent document ops. An agent writes
// `<workspace>/.seekertype/agent-inbox/<name>.md`; an optional first line
// `model: <id>` names the producer. SeekerType inserts the draft after the caret
// block of the open note as Provisional blocks (validated by core.editor_execute_agent_op)
// and moves the file to agent-done/ or agent-rejected/ with the outcome in its name.
// Nothing an agent writes is adopted without the user pressing Adopt in KAMMI.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import core "../core"

INBOX_MAX_BYTES :: 256 * 1024

@(private = "file")
inbox_seq: u64

@(private = "file")
move_to :: proc(src, dir, name, tag: string) {
	_ = os.make_directory_all(dir)
	dst, _ := filepath.join({dir, fmt.tprintf("%s.%s", name, tag)}, context.temp_allocator)
	if os.rename(src, dst) != nil do _ = os.remove(src)
}

agent_inbox_poll :: proc(a: ^App) {
	if !a.lease.valid || a.tts.active || a.drag != .None do return
	meta, _ := filepath.join({a.ws.root, core.META_DIR}, context.temp_allocator)
	inbox, _ := filepath.join({meta, "agent-inbox"}, context.temp_allocator)
	f, err := os.open(inbox)
	if err != nil do return
	infos, rerr := os.read_dir(f, -1, context.temp_allocator)
	os.close(f)
	if rerr != nil do return
	done, _ := filepath.join({meta, "agent-done"}, context.temp_allocator)
	rejected, _ := filepath.join({meta, "agent-rejected"}, context.temp_allocator)
	for fi in infos {
		if fi.type == .Directory || !strings.has_suffix(strings.to_lower(fi.name, context.temp_allocator), ".md") do continue
		if fi.size > INBOX_MAX_BYTES {
			move_to(fi.fullpath, rejected, fi.name, "too-large")
			set_status(a, "AGENT DRAFT REJECTED / OVER 256 KIB", true)
			continue
		}
		data, rderr := os.read_entire_file(fi.fullpath, context.temp_allocator)
		if rderr != nil do continue // still being written; try again next tick
		text := string(data)
		model := "local-inbox"
		if strings.has_prefix(text, "model:") {
			nl := strings.index_byte(text, '\n')
			line := nl < 0 ? text : text[:nl]
			model = strings.trim_space(line[len("model:"):])
			text = nl < 0 ? "" : text[nl + 1:]
		}
		err := agent_insert_markdown(a, text, model)
		if err == .None {
			move_to(fi.fullpath, done, fi.name, "applied")
		} else {
			move_to(fi.fullpath, rejected, fi.name, fmt.tprintf("%v", err))
			set_status(a, fmt.tprintf("AGENT DRAFT REJECTED / %v", err), true)
		}
	}
}

// Parse a Markdown draft and insert it after the caret block as Provisional blocks.
agent_insert_markdown :: proc(a: ^App, markdown: string, model: string) -> core.Agent_Error {
	tmp: core.Document
	core.document_init(&tmp)
	defer core.document_destroy(&tmp)
	core.document_load_markdown(&tmp, markdown)
	drafts := make([dynamic]core.Agent_Block_Draft, 0, len(tmp.blocks), context.temp_allocator)
	for &b in tmp.blocks {
		if len(b.text) == 0 && b.kind == .Paragraph do continue
		sb := strings.builder_make(context.temp_allocator)
		core.inline_export(&tmp, &b, &sb, nil, "")
		append(&drafts, core.Agent_Block_Draft{kind = b.kind, level = b.level, text = strings.to_string(sb)})
	}
	ed := &a.ed
	head := ed.sel.head
	anchor := core.Agent_Anchor{revision = ed.doc.revision, block_id = ed.doc.blocks[head.block].id, off = len(ed.doc.blocks[head.block].text)}
	inbox_seq += 1
	op := core.Agent_Op{
		kind           = .Insert_After,
		anchor         = anchor,
		blocks         = drafts[:],
		invocation     = u64(GetTickCount()) << 16 | (inbox_seq & 0xFFFF),
		model          = model,
		context_digest = core.editor_context_digest(ed),
	}
	rc, err := core.editor_execute_agent_op(ed, op)
	if err != .None do return err
	after_edit(a)
	kammi_keep_draft(a)
	set_status(a, fmt.tprintf("AGENT DRAFT / %d BLOCKS PROVISIONAL / REVIEW IN KAMMI", rc.count))
	a.drawer_open = true
	return .None
}
