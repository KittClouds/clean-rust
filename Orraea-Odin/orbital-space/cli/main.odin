package main

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import orb "../src"

hex32 :: proc(d: [32]u8) -> string {
	return fmt.tprintf("%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x",
		d[0],d[1],d[2],d[3],d[4],d[5],d[6],d[7],d[8],d[9],d[10],d[11],d[12],d[13],d[14],d[15],
		d[16],d[17],d[18],d[19],d[20],d[21],d[22],d[23],d[24],d[25],d[26],d[27],d[28],d[29],d[30],d[31])
}

main :: proc() {
	out := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i+1 < len(os.args) do out = os.args[i+1]
	}
	if out == "" { fmt.eprintln("usage: orbital-space-cli --out <receipt.json>"); os.exit(2) }
	_ = os.make_directory_all(filepath.dir(out))
	r := orb.run_all_gates()
	passed := r.o1 && r.o2 && r.o3 && r.o4 && r.o5
	state := passed ? "passed" : "failed"
	text := fmt.tprintf("{{\n  \"schema\": \"orraea.orbital-space.sprint1-receipt/v1\",\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"attempt\": \"orbital-space-a001\",\n  \"authority\": \"proposed\",\n  \"scientific_qualification\": \"HOLD\",\n  \"status\": \"{0:s}\",\n  \"O1_identity_and_fiber\": {1:v},\n  \"O2_operators\": {2:v},\n  \"O3_connections\": {3:v},\n  \"O4_holonomy\": {4:v},\n  \"O5_attractors_pack_warm_allocations\": {5:v},\n  \"warm_allocations_5000_calls\": {6:d},\n  \"pack_corruption_probes_rejected\": {7:d},\n  \"external_model_calls\": 0,\n  \"external_processes\": 0,\n  \"scientific_scope\": \"synthetic mathematical physiology checks; no production or real-corpus qualification\"\n}}\n",
		state,r.o1,r.o2,r.o3,r.o4,r.o5,r.warm_allocations,r.corruptions_rejected)
	if os.write_entire_file(out, transmute([]u8)text) != nil { fmt.eprintln("cannot write receipt"); os.exit(1) }
	ctx: sha2.Context_256
	sha2.init_256(&ctx); sha2.update(&ctx,transmute([]u8)text)
	digest:[32]u8; sha2.final(&ctx,digest[:])
	line:=fmt.tprintf("%s  %s\n",hex32(digest),filepath.base(out))
	if os.write_entire_file(fmt.tprintf("%s.sha256",out),transmute([]u8)line)!=nil { fmt.eprintln("cannot write digest sidecar"); os.exit(1) }
	fmt.print(text)
	fmt.printf("receipt_sha256=%s\n",hex32(digest))
	if !passed do os.exit(1)
}

