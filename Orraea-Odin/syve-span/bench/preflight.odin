package main

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import sy "../../syve/src"
import sw "../../syve-weave/src"

Doc_Row :: struct { doc_id, title, origin_path, text: string }
Corpus :: struct { docs: []Doc_Row }
Query_Row :: struct { query_id, query_text: string }
Questions :: struct { questions: []Query_Row }
Qrel_Row :: struct { query_id, doc_id: string, grade: f64 }
Qrels :: struct { qrels: []Qrel_Row }

Query_Change :: struct {
	query_id: string,
	base_ndcg: f64,
	r2a_ndcg: f64,
	delta: f64,
	changed_top10: bool,
}

r1_token_byte :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' || b >= 0x80
}

lower_hash :: proc "contextless" (raw: string) -> u64 {
	buf: [sw.MAX_TOK_LEN]u8
	n := min(len(raw), sw.MAX_TOK_LEN)
	for i in 0 ..< n {
		b := raw[i]
		if b >= 'A' && b <= 'Z' do b += 32
		buf[i] = b
	}
	return sw.ns_hash64(sw.NS_LITERAL, buf[:n])
}

add_doc_field :: proc(
	text: string,
	field: int,
	hash_to_id: ^map[u64]u32,
	term_count: ^u32,
	dtf: ^map[u32][sy.MAX_FIELDS]u16,
) -> u32 {
	i, n := 0, len(text)
	count: u32 = 0
	for i < n {
		for i < n && !r1_token_byte(text[i]) do i += 1
		if i >= n do break
		start := i
		for i < n && r1_token_byte(text[i]) do i += 1
		h := lower_hash(text[start:i])
		tid, ok := hash_to_id^[h]
		if !ok {
			tid = term_count^
			term_count^ += 1
			hash_to_id^[h] = tid
		}
		tf := dtf^[tid]
		if tf[field] < max(u16) do tf[field] += 1
		dtf^[tid] = tf
		count += 1
	}
	return count
}

add_query_terms :: proc(text: string, hash_to_id: ^map[u64]u32, out: ^[dynamic]sy.Query_Term) {
	clear(out)
	i, n := 0, len(text)
	for i < n {
		for i < n && !r1_token_byte(text[i]) do i += 1
		if i >= n do break
		start := i
		for i < n && r1_token_byte(text[i]) do i += 1
		h := lower_hash(text[start:i])
		if tid, ok := hash_to_id^[h]; ok {
			merged := false
			for &qt in out^ {
				if qt.term_id == tid { qt.q_weight += 1; merged = true; break }
			}
			if !merged && len(out^) < sy.MAX_QUERY_TERMS do append(out, sy.Query_Term{term_id = tid, q_weight = 1})
		}
	}
}

ndcg10 :: proc(hits: []sy.Scored_Hit, rels: map[u32]f64) -> f64 {
	dcg: f64 = 0
	for i in 0 ..< min(10, len(hits)) {
		if grade, ok := rels[hits[i].doc_id]; ok && grade > 0 {
			dcg += (math.pow(2, grade) - 1) / math.log2(f64(i) + 2)
		}
	}
	grades := make([dynamic]f64, 0, len(rels), context.temp_allocator)
	for _, grade in rels do append(&grades, grade)
	for i in 1 ..< len(grades) {
		v := grades[i]
		j := i - 1
		for j >= 0 && grades[j] < v { grades[j+1] = grades[j]; j -= 1 }
		grades[j+1] = v
	}
	idcg: f64 = 0
	for i in 0 ..< min(10, len(grades)) do idcg += (math.pow(2, grades[i]) - 1) / math.log2(f64(i) + 2)
	return dcg / idcg if idcg > 0 else 0
}

top10_changed :: proc(a, b: []sy.Scored_Hit) -> bool {
	if len(a) != len(b) do return true
	for i in 0 ..< min(10, len(a)) {
		if a[i].doc_id != b[i].doc_id do return true
	}
	return false
}

main :: proc() {
	cb, ce := os.read_entire_file_from_path("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\selection_v02\\G4V2_CORPUS_V01.json", context.allocator)
	qb, qe := os.read_entire_file_from_path("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\questions_v02\\QUESTION_SET_R23_FROZEN.json", context.allocator)
	rb, re := os.read_entire_file_from_path("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\judgments_v02\\FINAL_QRELS_R23.json", context.allocator)
	if ce != nil || qe != nil || re != nil { fmt.eprintln("input_read_failed"); os.exit(2) }
	defer { delete(cb); delete(qb); delete(rb) }
	corpus: Corpus; questions: Questions; qrels: Qrels
	if json.unmarshal(cb, &corpus) != nil || json.unmarshal(qb, &questions) != nil || json.unmarshal(rb, &qrels) != nil {
		fmt.eprintln("input_parse_failed"); os.exit(3)
	}
	defer { delete(corpus.docs); delete(questions.questions); delete(qrels.qrels) }

	n := len(corpus.docs)
	weight := [sy.MAX_FIELDS]f32{4, 2, 1.5, 1}
	weave_docs := make([]sw.Weave_Doc_Input, n)
	raw_docs := make([]sy.Raw_Doc, n)
	dtf := make([]map[u32][sy.MAX_FIELDS]u16, n)
	hash_to_id := make(map[u64]u32, max(1024, n*32))
	term_count: u32 = 0
	defer {
		delete(weave_docs); delete(raw_docs); delete(hash_to_id)
		for &m in dtf do delete(m)
		delete(dtf)
	}
	for d, di in corpus.docs {
		weave_docs[di] = sw.Weave_Doc_Input{ext_doc_id = u32(di), acl_mask = 1, fields = {d.title, "", d.origin_path, d.text}}
		dtf[di] = make(map[u32][sy.MAX_FIELDS]u16, 64)
		lens := [sy.MAX_FIELDS]u32{}
		lens[0] = add_doc_field(d.title, 0, &hash_to_id, &term_count, &dtf[di])
		lens[2] = add_doc_field(d.origin_path, 2, &hash_to_id, &term_count, &dtf[di])
		lens[3] = add_doc_field(d.text, 3, &hash_to_id, &term_count, &dtf[di])
		raw_docs[di] = sy.Raw_Doc{ext_doc_id = u32(di), acl_mask = 1, field_len = lens}
	}
	postings := make([][dynamic]sy.Raw_Posting, term_count)
	defer { for &p in postings do delete(p); delete(postings) }
	for di in 0 ..< n {
		for tid, tf in dtf[di] do append(&postings[tid], sy.Raw_Posting{ext_doc_id = u32(di), tf = tf})
	}
	terms := make([]sy.Raw_Term_Input, term_count)
	defer delete(terms)
	for tid in 0 ..< int(term_count) do terms[tid] = sy.Raw_Term_Input{term_hash = u64(tid+1), postings = postings[tid][:]}
	r1 := sy.syve_build_index(raw_docs, terms, weight, .O_LXQ_Plus, sy.DEFAULT_INDEX_CONFIG_V13)
	defer sy.syve_index_destroy(&r1)
	r1ws := sy.workspace_init(u32(n), 16)
	defer sy.workspace_destroy(&r1ws)
	r2 := sw.weave_build_index(weave_docs, weight, .O_LXQ_Plus, sw.DEFAULT_WEAVE_BUILD_OPTIONS)
	defer sw.weave_index_destroy(&r2)
	r2ws := sw.weave_workspace_init(u32(n), 16, true)
	defer sw.weave_workspace_destroy(&r2ws)
	base_hits := make([dynamic]sy.Scored_Hit, 0, 10)
	r2a_hits := make([dynamic]sy.Scored_Hit, 0, 10)
	query_terms := make([dynamic]sy.Query_Term, 0, sy.MAX_QUERY_TERMS)
	defer { delete(base_hits); delete(r2a_hits); delete(query_terms) }
	qrel_map := make(map[string]map[u32]f64, len(questions.questions))
	defer { for _, &m in qrel_map do delete(m); delete(qrel_map) }
	for qr in qrels.qrels {
		if qr.grade <= 0 do continue
		for d, di in corpus.docs {
			if d.doc_id == qr.doc_id {
				if !(qr.query_id in qrel_map) do qrel_map[qr.query_id] = make(map[u32]f64, 8)
				m := &qrel_map[qr.query_id]
				if old, ok := m^[u32(di)]; !ok || qr.grade > old do m^[u32(di)] = qr.grade
				break
			}
		}
	}
	changes := make([dynamic]Query_Change, 0, len(questions.questions))
	defer delete(changes)
	for q in questions.questions {
		if q.query_id == "Q24" || q.query_id == "Q27" || q.query_id == "Q52" || q.query_id == "Q53" do continue
		rels, ok := qrel_map[q.query_id]
		if !ok || len(rels) == 0 do continue
		add_query_terms(q.query_text, &hash_to_id, &query_terms)
		_ = sy.syve_search(&r1, &r1ws, query_terms[:], 1, 10, .O_LXQ_Plus, .Exhaustive_TAAT, &base_hits)
		base_score := ndcg10(base_hits[:], rels)
		_, _ = sw.weave_search_text(&r2, &r2ws, q.query_text, 1, 10, .O_LXQ_Plus, sw.COV_DISABLED, .Group_TAAT, &r2a_hits)
		r2a_score := ndcg10(r2a_hits[:], rels)
		append(&changes, Query_Change{query_id = q.query_id, base_ndcg = base_score, r2a_ndcg = r2a_score, delta = r2a_score-base_score, changed_top10 = top10_changed(base_hits[:], r2a_hits[:])})
	}
	slice.sort_by(changes[:], proc(a, b: Query_Change) -> bool { return a.delta < b.delta })
	fmt.println("suite=Gate4_V02_R23; comparison=R2_A_OLXQ_vs_R2_0_OLXQ; eligible_queries=", len(changes))
	sum_base, sum_r2a: f64 = 0, 0
	for c in changes { sum_base += c.base_ndcg; sum_r2a += c.r2a_ndcg }
	fmt.println("mean_baseline_nDCG10=", sum_base/f64(max(1, len(changes))), "; mean_R2A_nDCG10=", sum_r2a/f64(max(1, len(changes))), "; mean_delta=", (sum_r2a-sum_base)/f64(max(1, len(changes))))
	fmt.println("query_id,baseline_nDCG10,R2A_nDCG10,delta_nDCG10,top10_identity_changed")
	for i in 0 ..< min(5, len(changes)) {
		c := changes[i]
		fmt.printf("%s,%.6f,%.6f,%.6f,%t\n", c.query_id, c.base_ndcg, c.r2a_ndcg, c.delta, c.changed_top10)
	}
	changed := 0
	for c in changes do if c.changed_top10 do changed += 1
	fmt.println("queries_with_changed_top10_identity=", changed)
}
