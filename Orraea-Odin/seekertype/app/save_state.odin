package main

// What stands between the open note and its file: blocked saves that stay visible until
// they are settled, a lease check that notices outside changes before the next save does,
// and the banner that settles them. R08 shows "SAVE BLOCKED / …" and stops there; here
// either choice keeps the other version as a copy beside the note.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import core "../core"
import gx "../gfx"

BANNER_H :: 40
ALERT :: 0xe6a06f // R08 footer alert
LEASE_POLL_MS :: 2000
SAVE_RETRY_MS :: 5000

Save_Block :: enum u8 {
	None,
	Conflict,
	Write_Failed,
	Hall_Blocked,
	Hall_Read_Only,
}

Save_State :: struct {
	block:   Save_Block,
	lease:   core.Lease_State,
	polled:  u32, // tick of the last look at the file
	failed:  u32, // tick of the last failed write
	mtime:   time.Time, // when the file was last hashed
	hashed:  bool,
}

// A note was opened, saved or closed: nothing is blocked and the lease is fresh.
save_state_reset :: proc(a: ^App) {
	a.save = {lease = a.lease.valid ? .Held : .None}
}

// Autosave waits for the user after a conflict, and retries a failed write every 5 s.
save_may_retry :: proc(a: ^App) -> bool {
	switch a.save.block {
	case .Conflict:     return false
	case .Write_Failed: return GetTickCount() - a.save.failed >= SAVE_RETRY_MS
	case .None, .Hall_Blocked, .Hall_Read_Only:
	}
	return true
}

// Looks at the open file every 2 s; reads it only when its timestamp moved.
lease_poll :: proc(a: ^App) {
	s := &a.save
	if a.hall.active || !a.lease.valid || a.note < 0 do return
	now := GetTickCount()
	if now - s.polled < LEASE_POLL_MS do return
	s.polled = now
	mtime, err := os.modification_time_by_path(core.workspace_abs(&a.ws, a.lease.rel))
	if err == nil && s.hashed && mtime == s.mtime do return
	s.hashed = err == nil
	s.mtime = mtime
	state := core.workspace_lease_state(&a.ws, a.lease)
	if state == s.lease do return
	s.lease = state
	if s.block == .Conflict && state != .Changed do s.block = .None // it matches again, or is gone: saving works
	invalidate(a)
}

@(private = "file")
Banner :: enum u8 {None, Conflict, Changed, Missing, Write_Failed}

@(private = "file")
banner_kind :: proc(a: ^App) -> Banner {
	if a.hall.active || !a.lease.valid do return .None
	switch {
	case a.save.block == .Conflict: return .Conflict
	case a.save.lease == .Changed:  return a.ed.dirty ? .Conflict : .Changed
	case a.save.block == .Write_Failed: return .Write_Failed
	case a.save.lease == .Missing:  return .Missing
	}
	return .None
}

banner_height :: proc(a: ^App) -> f32 {
	return banner_kind(a) == .None ? 0 : BANNER_H
}

// The footer's short alert (R08 shows only actionable states there); "" = none.
save_alert :: proc(a: ^App) -> string {
	switch a.save.block {
	case .Conflict:       return "SAVE BLOCKED"
	case .Write_Failed:   return "SAVE FAILED"
	case .Hall_Blocked:   return "SAVE BLOCKED / DRAFT RETAINED"
	case .Hall_Read_Only: return "SAVE BLOCKED / HALL IS READ ONLY"
	case .None:
	}
	switch banner_kind(a) {
	case .Conflict:                return "SAVE BLOCKED"
	case .Changed:                 return "LEASE STALE"
	case .Missing:                 return "FILE GONE"
	case .Write_Failed, .None:
	}
	return ""
}

paint_banner :: proc(a: ^App, l: Center_Layout) {
	if l.banner_h == 0 do return
	kind := banner_kind(a)
	g := &a.gfx
	y := l.banner_y
	gx.fill_rect(g, l.x, y, l.w, l.banner_h, 0x2a211a)
	gx.fill_rect(g, l.x, y, l.w, 1, ALERT, 0.6)
	gx.fill_rect(g, l.x, y, 3, l.banner_h, ALERT)
	rx := l.x + l.w - 10
	action :: proc(a: ^App, id: Zone_Id, label: string, rx: ^f32, y: f32) {
		w, _ := gx.measure_text(&a.gfx, .UI_Bold, label)
		rx^ -= w + 20
		button(a, id, label, rx^, y + 7, BANNER_H - 14, false, 0, .UI_Bold, ACCENT)
		rx^ -= 4
	}
	text: string
	switch kind {
	case .None:
		return
	case .Conflict:
		text = "File changed on disk; your edits aren't saved. Both versions are kept."
		action(a, .Save_Use_Disk, "Use disk version", &rx, y)
		action(a, .Save_Keep_Mine, "Keep mine", &rx, y)
	case .Changed:
		text = "This file changed on disk since you opened it."
		action(a, .Save_Use_Disk, "Reload", &rx, y)
	case .Missing:
		text = "This file is no longer on disk. The next save writes it back."
		action(a, .Save_Retry, "Write it back", &rx, y)
	case .Write_Failed:
		text = "This note could not be written to disk. Trying again every 5 seconds."
		action(a, .Save_Retry, "Try now", &rx, y)
	}
	_, th := gx.measure_text(g, .UI, "Ag")
	gx.clip_push(g, l.x, y, max(rx - l.x - 6, 0), l.banner_h)
	gx.draw_text(g, .UI, text, l.x + 16, y + (l.banner_h - th) / 2, TEXT)
	gx.clip_pop(g)
}

@(private = "file")
leaf :: proc(rel: string) -> string {
	return rel[strings.last_index_byte(rel, '/') + 1:]
}

// A copy joined the workspace: the graph and search learn it like any saved note.
@(private = "file")
copy_added :: proc(a: ^App, rel, content: string) {
	if i := core.workspace_find(&a.ws, rel); i >= 0 do atlas_note_saved(a, a.ws.notes[i].rel, a.ws.notes[i].name, content)
}

@(private = "file")
keep_mine :: proc(a: ^App) {
	rel := strings.clone(a.lease.rel, context.temp_allocator)
	md := core.editor_markdown_persisted(&a.ed, context.temp_allocator)
	disk, _ := os.read_entire_file(core.workspace_abs(&a.ws, rel), context.temp_allocator)
	copy_rel, err := core.workspace_keep_mine(&a.ws, &a.lease, md)
	copy_rel = strings.clone(copy_rel, context.temp_allocator)
	ws_change_end(a, rel)
	if copy_rel != "" do copy_added(a, copy_rel, string(disk))
	if err != .None {
		set_status(a, err == .Conflict ? "SAVE BLOCKED / THE FILE CHANGED AGAIN" : "SAVE BLOCKED / THE DISK VERSION COULD NOT BE COPIED FIRST", true, 8000)
		return
	}
	core.editor_mark_saved(&a.ed)
	save_state_reset(a)
	atlas_note_saved(a, a.ws.notes[a.note].rel, a.ws.notes[a.note].name, md)
	if copy_rel == "" do set_status(a, fmt.tprintf("SAVED / REV %d", a.lease.revision))
	else do set_status(a, fmt.tprintf("SAVED / DISK VERSION KEPT AS %s", leaf(copy_rel)), false, 8000)
}

@(private = "file")
use_disk :: proc(a: ^App) {
	rel := strings.clone(a.lease.rel, context.temp_allocator)
	disk, rerr := os.read_entire_file(core.workspace_abs(&a.ws, rel), context.temp_allocator)
	if rerr != nil {
		set_status(a, "RELOAD BLOCKED / THE FILE COULD NOT BE READ", true)
		return
	}
	was_dirty := a.ed.dirty
	copy_rel := ""
	if was_dirty {
		md := core.editor_markdown_persisted(&a.ed, context.temp_allocator)
		made, ok := core.workspace_write_copy(&a.ws, rel, "my edits", md)
		copy_rel = strings.clone(made, context.temp_allocator)
		ws_change_end(a, rel)
		if !ok {
			set_status(a, "RELOAD BLOCKED / YOUR EDITS COULD NOT BE COPIED FIRST", true, 8000)
			return
		}
		copy_added(a, copy_rel, md)
	}
	a.ed.dirty = false // kept in the copy
	scroll := a.view.scroll
	if !open_note(a, a.note) {
		a.ed.dirty = was_dirty
		return
	}
	a.view.scroll = scroll // layout clamps it
	atlas_note_saved(a, a.ws.notes[a.note].rel, a.ws.notes[a.note].name, string(disk))
	if copy_rel == "" do set_status(a, "RELOADED FROM DISK")
	else do set_status(a, fmt.tprintf("RELOADED / YOUR EDITS KEPT AS %s", leaf(copy_rel)), false, 8000)
}

save_state_click :: proc(a: ^App, z: Zone) -> bool {
	#partial switch z.id {
	case .Save_Keep_Mine:
		keep_mine(a)
	case .Save_Use_Disk:
		use_disk(a)
	case .Save_Retry:
		save_note(a, true)
	case:
		return false
	}
	return true
}
