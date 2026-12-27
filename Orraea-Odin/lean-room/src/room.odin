// One visit to the room: Lean runs the source in one box, then the judge reads the
// compiled proof in a second box the author's code never touched.
package lean_room

import "core:crypto/hash"
import "core:encoding/hex"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"
import win "core:sys/windows"

SOURCE_MAX :: 512 * 1024
MESSAGES_MAX :: 40
MESSAGE_TEXT_MAX :: 3000
SECONDS_DEFAULT :: 120
SECONDS_MAX :: 300
PLACES :: 1 // `import Mathlib` alone takes over 8 GB, so visitors take turns
WAIT_SECONDS :: 240
GB :: uint(1) << 30
MEMORY_MAX :: 12 * GB
MEMORY_MIN :: 1 * GB
MEMORY_LEFT :: 2 * GB // always kept free for the user's own programs
MEMORY_SMALL :: 3 * GB // what a small part of Mathlib needs
LEAN_VERSION :: "4.37.1"
MATHLIB_VERSION :: "v4.37.1"

Room :: struct {
	root:      string, // holds toolchain, mathlib, room and runs
	lean_path: string,
	visits:    int,
}

Message :: struct {
	severity: string,
	line:     i64,
	column:   i64,
	text:     string,
}

Theorem :: struct {
	name, statement, verdict: string,
	axioms, own:              []string,
}

Axiom :: struct {
	name, statement: string,
}

Judgement :: struct {
	theorems:                 []Theorem,
	axioms:                   []Axiom,
	rejected, failed:         string,
	declarations:             i64,
}

Answer :: struct {
	status:        string,
	advice:        string `json:"advice,omitempty"`,
	theorems:      []Theorem `json:"theorems,omitempty"`,
	new_axioms:    []Axiom `json:"new_axioms,omitempty"`,
	checked_by:    []string `json:"checked_by,omitempty"`,
	messages:      []Message `json:"messages,omitempty"`,
	more_messages: int `json:"more_messages,omitempty"`,
	printed:       string `json:"printed,omitempty"`,
	seconds:       f64,
	peak_gb:       f64,
	source_sha256: string,
	lean:          string,
	mathlib:       string,
}

clip :: proc(s: string, n: int) -> string {
	if len(s) <= n do return s
	end := n
	for end > 0 && s[end] & 0xc0 == 0x80 do end -= 1
	return fmt.aprintf("%s … (%d more bytes)", s[:end], len(s) - end)
}

sha256 :: proc(data: []u8) -> string {
	digest := hash.hash_bytes(.SHA256, data, context.allocator)
	return string(hex.encode(digest, context.allocator))
}

path_of :: proc(room: ^Room, parts: ..string) -> string {
	all := make([]string, len(parts) + 1)
	all[0] = room.root
	copy(all[1:], parts)
	return strings.join(all, "\\")
}

room_open :: proc(root: string) -> (room: Room, err: Err) {
	room.root = root
	for need in ([?]string{"toolchain\\bin\\lean.exe", "toolchain\\bin\\con-leche.exe", "room\\judge.exe", "room\\names.tsv", "mathlib\\.lake\\packages"}) {
		if !os.exists(path_of(&room, need)) do return room, fmt.aprintf("the room is not installed: %s is missing", path_of(&room, need))
	}
	LIB :: ".lake\\build\\lib\\lean"
	paths: [dynamic]string
	append(&paths, path_of(&room, "mathlib", LIB))
	packages, list_err := os.read_all_directory_by_path(path_of(&room, "mathlib\\.lake\\packages"), context.allocator)
	if list_err != nil do return room, "the Mathlib packages could not be listed"
	for p in packages do if p.type == .Directory do append(&paths, path_of(&room, "mathlib\\.lake\\packages", p.name, LIB))
	room.lean_path = strings.join(paths[:], ";")
	os.make_directory(path_of(&room, "runs"))
	sweep(&room)
	return room, nil
}

// Folders left by a copy of this program that was ended in the middle of a visit.
sweep :: proc(room: ^Room) {
	left, err := os.read_all_directory_by_path(path_of(room, "runs"), context.allocator)
	if err != nil do return
	for e in left do if time.since(e.modification_time) > time.Hour {
		full := path_of(room, "runs", e.name)
		if e.type == .Directory {
			os.remove_all(full)
			DeleteAppContainerProfile(wide(container_name(e.name)))
		} else do os.remove(full)
	}
}

// What this visit may use, so that Lean gives up before the user's programs do.
memory_allowed :: proc() -> uint {
	status := win.MEMORYSTATUSEX{dwLength = size_of(win.MEMORYSTATUSEX)}
	if !win.GlobalMemoryStatusEx(&status) do return MEMORY_MIN
	free := uint(status.ullAvailPageFile)
	if free < MEMORY_LEFT + MEMORY_MIN do return 0
	return min(free - MEMORY_LEFT, MEMORY_MAX)
}

source_of :: proc(args: json.Object) -> (source: string, err: Err) {
	for key in args do switch key {
	case "code", "file", "seconds":
	case:
		return "", fmt.aprintf("INVALID: unknown argument %q", key)
	}
	code, has_code := args["code"].(json.String)
	file, has_file := args["file"].(json.String)
	if has_code == has_file do return "", "INVALID: give either code or file, as text"
	if has_code do source = code
	else {
		if !filepath.is_abs(file) || !strings.has_suffix(file, ".lean") do return "", "INVALID: file must be a full path to a .lean file"
		info, stat_err := os.stat(file, context.allocator)
		if stat_err != nil || info.type != .Regular do return "", "INVALID: file not found"
		if info.size > SOURCE_MAX do return "", "INVALID: the source is larger than 512 KB"
		data, read_err := os.read_entire_file(file, context.allocator)
		if read_err != nil do return "", "INVALID: file could not be read"
		source = string(data)
	}
	if len(source) > SOURCE_MAX do return "", "INVALID: the source is larger than 512 KB"
	if strings.trim_space(source) == "" do return "", "INVALID: the source is empty"
	return source, nil
}

seconds_of :: proc(args: json.Object) -> (seconds: int, err: Err) {
	#partial switch v in args["seconds"] {
	case nil, json.Null:
		return SECONDS_DEFAULT, nil
	case json.Integer:
		if v >= 1 && v <= SECONDS_MAX do return int(v), nil
	case json.Float:
		if v == f64(int(v)) && v >= 1 && v <= SECONDS_MAX do return int(v), nil
	}
	return 0, fmt.aprintf("INVALID: seconds must be a whole number from 1 to %d", SECONDS_MAX)
}

stopped :: proc(answer: ^Answer, out: Outcome, seconds: int, memory: uint) -> bool {
	stop := out.stop
	// Lean ends with an ordinary failure when Windows refuses it memory.
	if stop == .None && out.exit != 0 && (strings.contains(out.printed, "failed to allocate ") || strings.contains(out.printed, "INTERNAL PANIC: out of memory")) do stop = .Memory
	switch stop {
	case .None:
		return false
	case .Memory:
		answer.status = "stopped_memory"
		if memory < MEMORY_SMALL do answer.advice = fmt.aprintf("This computer is short of memory: it could spare only %.1f GB just now, and even a small part of Mathlib needs about 3. Your proof may be fine. Try again later.", f64(memory) / f64(GB))
		else do answer.advice = fmt.aprintf("Lean ran out of memory. This computer could spare %.1f GB just now, and all of `import Mathlib` needs about 9. Import only the parts you use, for example Mathlib.Data.Nat.Prime.Infinite.", f64(memory) / f64(GB))
	case .Time:
		answer.status = "stopped_time"
		answer.advice = fmt.aprintf("Stopped after %d seconds. The most you can ask for is %d.", seconds, SECONDS_MAX)
	case .Output:
		answer.status, answer.advice = "stopped_output", "The program wrote more than 256 MB."
	}
	return true
}

count :: proc(answer: ^Answer, out: Outcome) {
	answer.seconds += out.seconds
	answer.peak_gb = max(answer.peak_gb, f64(out.peak_bytes) / f64(GB))
}

// Lean prints one JSON object for each message. Anything else was printed by the source.
read_messages :: proc(answer: ^Answer, printed: string) {
	Position :: struct {
		line, column: i64,
	}
	Line :: struct {
		severity, data: string,
		pos:            Position,
	}
	messages: [dynamic]Message
	other: strings.Builder
	seen := 0
	rest := printed
	for line in strings.split_lines_iterator(&rest) {
		if line == "" do continue
		m: Line
		if line[0] == '{' && json.unmarshal_string(line, &m) == nil && m.severity != "" {
			seen += 1
			// Errors are never crowded out by chatter.
			if len(messages) < MESSAGES_MAX || m.severity == "error" && len(messages) < 2 * MESSAGES_MAX {
				append(&messages, Message{m.severity, m.pos.line, m.pos.column, clip(m.data, MESSAGE_TEXT_MAX)})
			}
			continue
		}
		if strings.builder_len(other) < MESSAGE_TEXT_MAX do fmt.sbprintln(&other, line)
	}
	answer.messages = messages[:]
	answer.more_messages = seen - len(messages)
	answer.printed = clip(strings.to_string(other), MESSAGE_TEXT_MAX)
}

visit :: proc(room: ^Room, args: json.Object) -> (answer: Answer, err: Err) {
	source := source_of(args) or_return
	seconds := seconds_of(args) or_return
	answer.lean, answer.mathlib = LEAN_VERSION, MATHLIB_VERSION
	answer.source_sha256 = sha256(transmute([]u8)source)

	place, ok := place_take(PLACES, WAIT_SECONDS)
	if !ok do return answer, "BUSY: other agents are using the room. Try again in a few minutes."
	defer place_give_back(place)
	memory := memory_allowed()
	if memory == 0 do return answer, "BUSY: this computer is short of memory right now. Try again later."

	room.visits += 1
	id := fmt.aprintf("%d-%d-%d", win.GetCurrentProcessId(), time.to_unix_nanoseconds(time.now()), room.visits)
	runs, bin := path_of(room, "runs"), path_of(room, "toolchain\\bin")
	work := box_make(runs, id, "work") or_return
	defer box_remove(work)
	if os.write_entire_file(path_of(room, "runs", fmt.aprintf("%s-work\\Room.lean", id)), source) != nil do return answer, "SANDBOX: the source could not be written"

	command := fmt.aprintf("\"%s\\lean.exe\" --json -j 4 -o Room.olean Room.lean", bin)
	out := box_run(work, command, bin, room.lean_path, seconds, memory) or_return
	count(&answer, out)
	read_messages(&answer, out.printed)
	if stopped(&answer, out, seconds, memory) do return
	if out.exit != 0 {
		answer.status = "errors" if out.exit == 1 else "crashed"
		if out.exit != 1 do answer.advice = fmt.aprintf("Lean ended with code 0x%x.", out.exit)
		return
	}
	err = judge(room, &answer, work, id, seconds, memory)
	return
}

judge :: proc(room: ^Room, answer: ^Answer, work: Box, id: string, seconds: int, memory: uint) -> Err {
	runs, bin := path_of(room, "runs"), path_of(room, "toolchain\\bin")
	bench := box_make(runs, id, "judge") or_return
	defer box_remove(bench)
	for name in ([?]string{"Room.olean", "Room.olean.server", "Room.olean.private"}) {
		from := fmt.aprintf("%s\\%s", work.home, name)
		if !os.exists(from) do continue
		data, read_err := os.read_entire_file(from, context.allocator)
		if read_err != nil || os.write_entire_file(fmt.aprintf("%s\\%s", bench.home, name), data) != nil do return "SANDBOX: the compiled proof could not be moved"
	}
	out := box_run(bench, fmt.aprintf("\"%s\" Room.olean Room.ndjson", path_of(room, "room\\judge.exe")), bin, room.lean_path, SECONDS_MAX, memory) or_return
	count(answer, out)
	if stopped(answer, out, SECONDS_MAX, memory) do return nil
	said := strings.trim_space(out.printed)
	if i := strings.last_index_byte(said, '\n'); i >= 0 do said = said[i + 1:]
	j: Judgement
	if json.unmarshal_string(said, &j) != nil || out.exit != 0 {
		answer.status = "not_judged"
		if said == "" && memory < MEMORY_SMALL do answer.advice = fmt.aprintf("Lean accepted the source, but the check of the proof had no room to finish: this computer could spare only %.1f GB just now. Try again later.", f64(memory) / f64(GB))
		else do answer.advice = clip(fmt.aprintf("Lean accepted the source, but the proof could not be read back: %s", j.failed if j.failed != "" else said), MESSAGE_TEXT_MAX)
		return nil
	}
	if j.rejected != "" {
		answer.status = "rejected"
		answer.advice = clip(fmt.aprintf("The source got past Lean's front end, but the kernel refuses it: %s", j.rejected), MESSAGE_TEXT_MAX)
		return nil
	}
	checked: [dynamic]string
	append(&checked, "Lean kernel")
	if os.exists(fmt.aprintf("%s\\Room.ndjson", bench.home)) {
		out = box_run(bench, fmt.aprintf("\"%s\\con-leche.exe\" --jobs=4 Room.ndjson", bin), bin, "", SECONDS_MAX, memory) or_return
		count(answer, out)
		switch {
		case out.stop == .None && out.exit == 0:
			append(&checked, "con-leche")
		case out.stop == .None && out.exit == 1:
			answer.status = "rejected"
			answer.advice = clip(fmt.aprintf("Lean's kernel accepts this, but the second checker refuses it: %s", out.printed), MESSAGE_TEXT_MAX)
			return nil
		case:
			answer.advice = clip(fmt.aprintf("The second checker gave no answer: %s", out.printed if out.printed != "" else "it was stopped"), MESSAGE_TEXT_MAX)
		}
	}
	answer.status = "ok"
	answer.theorems, answer.new_axioms, answer.checked_by = j.theorems, j.axioms, checked[:]
	return nil
}
