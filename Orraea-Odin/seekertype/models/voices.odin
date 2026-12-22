package seeker_models

// The Reader's voice library: the profiles R08 enrolled, read only. A profile is a postcard
// record named by its fingerprint; a cloned voice's codes sit beside it as <hash>.breeze or
// <hash>.qwen, and the hash is checked when the voice is opened.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import ba "../../bionic-audio/src"

VOICE_LIBRARY :: `C:\phoenix-tts\reader-storage\voices`

Voice_Kind :: enum u8 {Reference, Design, Qwen, Supertonic}

Voice_Entry :: struct {
	key, name, description: string, // owned
	kind: Voice_Kind,
	spec: Voice_Spec,
}

// What the engine needs to speak as a voice.
Voice_Spec :: struct {
	asset:       string, // empty: designed from the instruction
	hash:        [32]u8,
	instruction: string,
	seed:        u64,
}

voice_usable :: proc(e: Voice_Entry) -> bool {return e.kind == .Reference || e.kind == .Design}

@(private = "file")
Cursor :: struct {b: []u8, ok: bool}

@(private = "file")
take :: proc(c: ^Cursor, n: int) -> []u8 {
	if !c.ok || n < 0 || n > len(c.b) {
		c.ok = false
		return nil
	}
	out := c.b[:n]
	c.b = c.b[n:]
	return out
}

@(private = "file")
varint :: proc(c: ^Cursor) -> (v: u64) {
	for shift := uint(0); shift < 64; shift += 7 {
		b := take(c, 1)
		if !c.ok do return 0
		v |= u64(b[0] & 0x7f) << shift
		if b[0] & 0x80 == 0 do return
	}
	c.ok = false
	return 0
}

@(private = "file")
text :: proc(c: ^Cursor) -> string {
	n := varint(c)
	if n > 4096 do c.ok = false
	return string(take(c, int(min(n, 4097))))
}

// Strings in the result point into `data`.
voice_profile_parse :: proc(data: []u8) -> (name, description, delivery: string, encoded: [32]u8, reference: bool, seed: u64, ok: bool) {
	c := Cursor{data, true}
	take(&c, 32) // id
	varint(&c)   // revision
	name = text(&c)
	description = text(&c)
	if tag := take(&c, 1); c.ok && tag[0] == 1 {
		reference = true
		copy(encoded[:], take(&c, 32))
		take(&c, 4 * 32) // recording, transcript, model and codec identities
	} else if c.ok && tag[0] != 0 {
		c.ok = false
	}
	delivery = text(&c)
	seed = varint(&c)
	ok = c.ok && len(c.b) == 0 && strings.trim_space(name) != ""
	return
}

voice_library_read :: proc(dir: string, out: ^[dynamic]Voice_Entry) {
	files, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil do return
	first := len(out)
	for f in files {
		if len(f.name) != 64 || f.size > 32768 do continue
		data, rerr := os.read_entire_file(f.fullpath, context.temp_allocator)
		if rerr != nil do continue
		name, description, delivery, encoded, reference, seed, ok := voice_profile_parse(data)
		if !ok do continue
		e := Voice_Entry{key = strings.clone(f.name), name = strings.clone(name), description = strings.clone(description)}
		e.spec.seed = seed
		if reference {
			hb: [64]u8
			stem := ba.blake3_to_hex(encoded, &hb)
			breeze, _ := filepath.join({dir, fmt.tprintf("%s.breeze", stem)}, context.temp_allocator)
			e.kind = os.exists(breeze) ? .Reference : .Qwen
			if e.kind == .Reference do e.spec.asset = strings.clone(breeze)
			e.spec.hash = encoded
			e.spec.instruction = strings.clone(delivery)
		} else if strings.has_prefix(description, "Fixed ") && strings.contains(description, "runs on CPU") {
			e.kind = .Supertonic
		} else {
			e.kind = .Design
			e.spec.instruction = delivery == "" ? strings.clone(description) : fmt.aprintf("%s %s", description, delivery)
		}
		append(out, e)
	}
	slice.sort_by(out[first:], proc(a, b: Voice_Entry) -> bool {return a.name < b.name})
}

voice_design_key :: proc(name: string) -> string {return fmt.tprintf("design:%s", name)}

voice_design_entry :: proc(name, description: string) -> Voice_Entry {
	d := strings.clone(description)
	return {key = strings.clone(voice_design_key(name)), name = strings.clone(name), description = d, kind = .Design, spec = {instruction = d, seed = 42}}
}

voice_library_destroy :: proc(v: ^[dynamic]Voice_Entry) {
	for e in v {
		if raw_data(e.spec.instruction) != raw_data(e.description) do delete(e.spec.instruction)
		delete(e.spec.asset)
		delete(e.key)
		delete(e.name)
		delete(e.description)
	}
	delete(v^)
}
