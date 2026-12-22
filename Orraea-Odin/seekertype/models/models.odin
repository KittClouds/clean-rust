package seeker_models

// SeekerType's model runtime: the two Odin model ports, used in-process, read-only.
//
//   crystallis-ner  GLiNER 2.5 Small crystal (Q8-Q8V)  ── dynamic NER   (R08: phoenix producer GLiNER)
//   bionic-jina     Jina v5 Text Nano crystal (Q8_Row)  ── embeddings    (R08: semantic shadow embedder)
//
// Both engines share the device's primary CUDA context through kitsune-cuda, so every call
// here must come from one thread: the app's model worker owns a Models value outright.
// GPU first; when CUDA is unavailable each engine falls back to its AVX2 CPU path.
//
// Not here: R08's ModernBERT NLI adjudicator (no Odin port exists) and TTS / OpenRouter
// (deferred by the owner).

import "core:math"
import "core:os"
import "core:strings"
import "core:time"
import core "../core"
import cner "../../crystallis-ner/src"
import bj "../../bionic-jina/src"

DIM :: bj.HIDDEN_SIZE // 768

DEFAULT_NER_CRYSTAL :: `C:\crystallis-ner-target\gliner25-small-q8-q8v.grbin01`
DEFAULT_JINA_CRYSTAL :: `C:\bionic-jina-target\jina-v5-c6b-q8v.bjin01`

// The label set crystallis-ner was qualified on (gold probe F1 0.986 at Q8-Q8V).
NER_LABELS := [?]string{"character", "faction", "location", "item", "concept"}
NER_THRESHOLD :: f32(0.5)
NER_WINDOW_WORDS :: 300 // a paragraph longer than this is split on word boundaries

ner_label_kind :: proc(label: string) -> core.Entity_Kind {
	switch label {
	case "character": return .Character
	case "faction":   return .Faction
	case "location":  return .Location
	case "concept":   return .Concept
	}
	return .Custom // "item": SeekerType has no item lane; it lands as Custom "Item"
}

Engine_Path :: enum u8 {None, Gpu, Cpu}

Model_State :: enum u8 {Off, Ready, Failed}

Models :: struct {
	state:        Model_State,
	error:        string, // static text
	ner_path:     Engine_Path,
	jina_path:    Engine_Path,
	ner_ms:       f64,
	jina_ms:      f64,
	device:       string, // owned
	ner_loaded, jina_loaded, bpe_ok, scratch_ok: bool,

	ner_crystal:  cner.Crystal,
	ner_gpu:      cner.Gpu_Engine,
	ner_cpu:      cner.Cpu_Engine,
	ner_scratch:  cner.Ner_Scratch,

	jina_crystal: bj.Crystal,
	jina_gpu:     bj.Gpu_Engine,
	jina_cpu:     bj.Cpu_Engine,
	bpe:          bj.Bpe_Tokenizer,
	bpe_scratch:  bj.Bpe_Scratch,
}

// Loads both crystals and brings up their engines. Safe to call again after a failure.
models_warm :: proc(m: ^Models, ner_path := DEFAULT_NER_CRYSTAL, jina_path := DEFAULT_JINA_CRYSTAL) -> bool {
	if m.state == .Ready do return true
	models_destroy(m)
	m^ = {}
	if !os.exists(ner_path) {
		m.state, m.error = .Failed, "The NER crystal is missing (crystallis-ner-target)."
		return false
	}
	if !os.exists(jina_path) {
		m.state, m.error = .Failed, "The embedder crystal is missing (bionic-jina-target)."
		return false
	}

	t0 := time.tick_now()
	c, ok := cner.crystal_load(ner_path, require_verified = true, keep_device_sections = true)
	if !ok {
		m.state, m.error = .Failed, "The NER crystal failed verification."
		return false
	}
	m.ner_crystal = c
	m.ner_loaded = true
	if cner.gpu_engine_init(&m.ner_gpu, &m.ner_crystal, max_batch = 1, max_q = 16, enable_graphs = true) {
		m.ner_path = .Gpu
		if len(m.ner_gpu.drv.device_name) > 0 do m.device = strings.clone(m.ner_gpu.drv.device_name)
	} else if cner.cpu_engine_init(&m.ner_cpu, &m.ner_crystal, max_q = 16) {
		m.ner_path = .Cpu
	} else {
		m.state, m.error = .Failed, "Neither the GPU nor the CPU NER engine started."
		models_destroy(m)
		return false
	}
	cner.scratch_init(&m.ner_scratch)
	m.scratch_ok = true
	m.ner_ms = time.duration_milliseconds(time.tick_since(t0))

	t1 := time.tick_now()
	jc, jok := bj.crystal_open(jina_path, false, true)
	if !jok {
		m.state, m.error = .Failed, "The embedder crystal did not open."
		models_destroy(m)
		return false
	}
	m.jina_crystal = jc
	m.jina_loaded = true
	if bj.gpu_engine_init(&m.jina_gpu, &m.jina_crystal, 24, 2048, true) {
		m.jina_path = .Gpu
	} else if bj.cpu_engine_init(&m.jina_cpu, &m.jina_crystal) {
		m.jina_path = .Cpu
	} else {
		m.state, m.error = .Failed, "Neither the GPU nor the CPU embedder started."
		models_destroy(m)
		return false
	}
	if !bj.bpe_tokenizer_init(&m.bpe, m.jina_crystal.bpe_raw) {
		m.state, m.error = .Failed, "The embedder tokenizer did not load."
		models_destroy(m)
		return false
	}
	m.bpe_ok = true
	bj.bpe_scratch_init(&m.bpe_scratch)
	m.jina_ms = time.duration_milliseconds(time.tick_since(t1))
	m.state = .Ready
	return true
}

models_destroy :: proc(m: ^Models) {
	if m.bpe_ok {
		bj.bpe_scratch_destroy(&m.bpe_scratch)
		bj.bpe_tokenizer_destroy(&m.bpe)
	}
	switch m.jina_path {
	case .Gpu: bj.gpu_engine_destroy(&m.jina_gpu)
	case .Cpu: bj.cpu_engine_destroy(&m.jina_cpu)
	case .None:
	}
	if m.jina_loaded do bj.crystal_destroy(&m.jina_crystal)
	if m.scratch_ok do cner.scratch_destroy(&m.ner_scratch)
	switch m.ner_path {
	case .Gpu: cner.gpu_engine_destroy(&m.ner_gpu)
	case .Cpu: cner.cpu_engine_destroy(&m.ner_cpu)
	case .None:
	}
	if m.ner_loaded do cner.crystal_destroy(&m.ner_crystal)
	if len(m.device) > 0 do delete(m.device)
	state, err := m.state, m.error
	m^ = {}
	if state == .Failed do m.state, m.error = state, err
}

// ------------------------------------------------------------------ NER

Found :: struct {
	kind:       core.Entity_Kind,
	label:      string, // static (one of NER_LABELS)
	surface:    string, // owned
	start, end: u32,    // bytes in the note text
	score:      f32,
}

@(private = "file")
ner_window :: proc(m: ^Models, text: string) -> ([]cner.Mention, bool) {
	switch m.ner_path {
	case .Gpu: return cner.gpu_extract(&m.ner_gpu, text, NER_LABELS[:], &m.ner_scratch, NER_THRESHOLD, true)
	case .Cpu: return cner.cpu_extract(&m.ner_cpu, text, NER_LABELS[:], &m.ner_scratch, NER_THRESHOLD, true)
	case .None:
	}
	return nil, false
}

// Runs dynamic NER over a note's prose paragraphs (code fences skipped), window by window.
// Appends one Found per mention; the caller owns each surface.
models_ner :: proc(m: ^Models, text: string, out: ^[dynamic]Found) -> (windows: int, ok: bool) {
	if m.state != .Ready do return 0, false
	ok = true
	paras := make([dynamic][2]u32, 0, 64, context.temp_allocator)
	split_paragraphs(text, &paras)
	for p in paras {
		lo, hi := p[0], p[1]
		for lo < hi {
			// cut at NER_WINDOW_WORDS words, on whitespace
			words, cut, in_word := 0, hi, false
			for i in lo ..< hi {
				ws := text[i] == ' ' || text[i] == '\n' || text[i] == '\t' || text[i] == '\r'
				if !ws && !in_word {
					words += 1
					if words > NER_WINDOW_WORDS {cut = i; break}
				}
				in_word = !ws
			}
			ms, wok := ner_window(m, text[lo:cut])
			windows += 1
			if !wok {ok = false; break}
			for mt in ms {
				s, e := lo + mt.start_byte, lo + mt.end_byte
				if e <= s || int(e) > len(text) do continue
				append(out, Found{
					kind = ner_label_kind(mt.label), label = mt.label,
					surface = strings.clone(text[s:e]), start = s, end = e, score = mt.score,
				})
			}
			lo = cut
		}
	}
	return
}

// Prose paragraphs of a Markdown note: blank-line separated, fenced code and front matter
// skipped, leading/trailing whitespace trimmed. Byte ranges into text.
split_paragraphs :: proc(text: string, out: ^[dynamic][2]u32) {
	i, n := 0, len(text)
	in_fence := false
	start := -1
	last := -1
	flush :: proc(text: string, out: ^[dynamic][2]u32, start, last: int) {
		if start < 0 || last <= start do return
		s, e := start, last
		for s < e && (text[s] == ' ' || text[s] == '\t' || text[s] == '#' || text[s] == '>' || text[s] == '-' || text[s] == '*') do s += 1
		for e > s && (text[e - 1] == ' ' || text[e - 1] == '\t' || text[e - 1] == '\r') do e -= 1
		if e > s do append(out, [2]u32{u32(s), u32(e)})
	}
	for i < n {
		j := i
		for j < n && text[j] != '\n' do j += 1
		line := strings.trim_space(text[i:j])
		if strings.has_prefix(line, "```") || strings.has_prefix(line, "~~~") {
			flush(text, out, start, last)
			start = -1
			in_fence = !in_fence
		} else if in_fence {
		} else if len(line) == 0 {
			flush(text, out, start, last)
			start = -1
		} else if strings.has_prefix(line, "#") {
			// headings stand alone
			flush(text, out, start, last)
			start = -1
			flush(text, out, i, j)
		} else {
			if start < 0 do start = i
			last = j
		}
		i = j + 1
	}
	flush(text, out, start, last)
}

// ------------------------------------------------------------------ embeddings

// Embeds texts with the given instruction prefix ("Query: " or "Document: ").
// out holds len(texts) * DIM floats; rows are L2-normalised.
models_embed :: proc(m: ^Models, texts: []string, prefix: string, out: []f32) -> bool {
	if m.state != .Ready || len(out) < len(texts) * DIM do return false
	BATCH :: 24
	seqs := make([dynamic][]i32, 0, BATCH, context.temp_allocator)
	for base := 0; base < len(texts); base += BATCH {
		clear(&seqs)
		top := min(base + BATCH, len(texts))
		for t in texts[base:top] {
			s := strings.concatenate({prefix, t}, context.temp_allocator)
			toks := bj.bpe_encode(&m.bpe, s, &m.bpe_scratch, 512, true)
			append(&seqs, slice_clone_i32(toks))
		}
		dst := out[base * DIM:top * DIM]
		ok := false
		switch m.jina_path {
		case .Gpu: ok = bj.gpu_embed_tokens(&m.jina_gpu, &m.jina_crystal, seqs[:], DIM, dst)
		case .Cpu: ok = bj.cpu_embed_tokens(&m.jina_cpu, &m.jina_crystal, seqs[:], DIM, dst)
		case .None:
		}
		if !ok do return false
	}
	for r in 0 ..< len(texts) do normalize(out[r * DIM:(r + 1) * DIM])
	return true
}

@(private = "file")
slice_clone_i32 :: proc(s: []i32) -> []i32 {
	out := make([]i32, len(s), context.temp_allocator)
	copy(out, s)
	return out
}

normalize :: proc(v: []f32) {
	s: f32 = 0
	for x in v do s += x * x
	if s <= 0 do return
	inv := 1 / math.sqrt(s)
	for &x in v do x *= inv
}
