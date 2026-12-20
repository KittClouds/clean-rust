package mnemosyne_bc01

import "core:testing"

@(private)
a006_test_hmm_wire_record :: proc(seq:u64, stratum,cluster:u16) -> A006_V2_Record {
	r:=A006_V2_Record{seq=seq,kind=A006_V2_KIND_HMM,stratum_id=stratum,cluster_id=cluster,body_len=24}
	r.body[0]=2
	a006_put_u64(r.body[:],8,3)
	a006_put_u64(r.body[:],16,5)
	return r
}

@(private)
a006_test_curv_wire_record :: proc(seq:u64, stratum,cluster:u16) -> A006_V2_Record {
	r:=A006_V2_Record{seq=seq,kind=A006_V2_KIND_CURVATURE,stratum_id=stratum,cluster_id=cluster,body_len=32}
	a006_put_u16(r.body[:],0,2)
	a006_put_u64(r.body[:],8,transmute(u64)f64(1.25))
	a006_put_u64(r.body[:],16,transmute(u64)f64(0.5))
	a006_put_u64(r.body[:],24,transmute(u64)f64(-0.25))
	return r
}

@(test)
test_a006_v2_wire_roundtrip_mixed_records_and_chain :: proc(t:^testing.T) {
	records: [3]A006_V2_Record
	records[0]=a006_test_hmm_wire_record(100,7,1)
	records[1]=a006_test_curv_wire_record(101,7,2)
	records[2]=A006_V2_Record{seq=102,kind=A006_V2_KIND_RETRACTION,stratum_id=7,cluster_id=1,body_len=8}
	a006_put_u64(records[2].body[:],0,100)
	zero:[32]u8
	frontier:[32]u8
	frontier[0]=0x5a
	b0:=a006_v2_build_cold_image(records[:],1,0,zero,frontier,1024)
	if !testing.expect(t,b0.status==.Ok && len(b0.bytes)>0,"A006 builds a first-generation mixed v2 archive") { return }
	v0:=a006_v2_validate_cold_image(b0.bytes,.Read_Only_Summary,0,zero)
	if !testing.expect(t,v0.status==.Ok && v0.record_count==3 && v0.chunk_count==1 && v0.gen_id==1,"A006 validates variable records and exact chunk counts") { delete(b0.bytes); return }
	b1:=a006_v2_build_cold_image(records[:],2,1,b0.envelope.envelope_digest,frontier,1024)
	if !testing.expect(t,b1.status==.Ok,"A006 seals a child generation against the native parent digest") { delete(b0.bytes); return }
	v1:=a006_v2_validate_cold_image(b1.bytes,.Revision_Capable_Crystal,1,b0.envelope.envelope_digest)
	if !testing.expect(t,v1.status==.Ok && v1.envelope.parent_gen_id==1,"native cbwa v2.5 chain verification accepts the bound child") { delete(b0.bytes); delete(b1.bytes); return }
	wrong_parent:[32]u8
	if !testing.expect(t,a006_v2_validate_cold_image(b1.bytes,.Revision_Capable_Crystal,1,wrong_parent).status==.Envelope_Invalid,"broken parent digest is refused") { delete(b0.bytes); delete(b1.bytes); return }
	delete(b0.bytes);delete(b1.bytes)
}

@(test)
test_a006_v2_wire_tamper_and_framing_refusal :: proc(t:^testing.T) {
	r:=a006_test_hmm_wire_record(1,9,3)
	zero:[32]u8
	built:=a006_v2_build_cold_image([]A006_V2_Record{r},1,0,zero,zero,1024)
	if !testing.expect(t,built.status==.Ok,"valid v2 record builds") do return
	image:=built.bytes
	body_at:=FILE_HEADER_BYTES+ENVELOPE_BYTES+CHUNK_HEADER_BYTES+A006_V2_RECORD_HEADER_BYTES
	image[body_at] = image[body_at] ~ 1
	if !testing.expect(t,a006_v2_validate_cold_image(image,.Read_Only_Summary,0,zero).status==.Chunk_Digest_Mismatch,"one-bit HMM payload change breaks the chunk commitment") { delete(built.bytes);return }
	image[body_at] = image[body_at] ~ 1
	image[28]=0
	if !testing.expect(t,a006_v2_validate_cold_image(image,.Read_Only_Summary,0,zero).status==.Header_Invalid,"clearing the varlen flag refuses the v2 file") { delete(built.bytes);return }
	delete(built.bytes)
}

@(test)
test_a006_v2_wal_scan_tail_and_midstream_corruption :: proc(t:^testing.T) {
	r0:=a006_test_hmm_wire_record(40,2,1)
	r1:=A006_V2_Record{seq=41,kind=A006_V2_KIND_RETRACTION,stratum_id=2,cluster_id=1,body_len=8}
	a006_put_u64(r1.body[:],0,40)
	bytes:[512]u8
	n0,s0:=a006_v2_wal_encode(bytes[:],4,&r0)
	n1,s1:=a006_v2_wal_encode(bytes[n0:],4,&r1)
	if !testing.expect(t,s0==.Ok && s1==.Ok && n0>0 && n1>0,"v2 WAL frames encode into MWAL without sidecar payloads") do return
	full:=bytes[:n0+n1]
	scan:=a006_v2_wal_scan(full,4,40)
	if !testing.expect(t,scan.status==.Ok && scan.record_count==2 && scan.last_seq==41,"two framed events scan in monotonic sequence order") do return
	corrupt:[512]u8
	copy(corrupt[:],full)
	corrupt[A006_V2_WAL_HEADER_BYTES+A006_V2_RECORD_HEADER_BYTES] = corrupt[A006_V2_WAL_HEADER_BYTES+A006_V2_RECORD_HEADER_BYTES] ~ 1
	bad:=a006_v2_wal_scan(corrupt[:n0+n1],4,40)
	if !testing.expect(t,bad.status==.Wal_Midstream_Corruption,"interior v2 WAL corruption fails closed") do return
	torn:=a006_v2_wal_scan(full[:n0+n1-2],4,40)
	if !testing.expect(t,torn.status==.Wal_Torn_Tail && torn.record_count==1,"incomplete final v2 frame is isolated as a torn tail") do return
}

@(test)
test_a006_v2_commitment_covers_hmm_curvature_and_retraction_fields :: proc(t:^testing.T) {
	records: [3]A006_V2_Record
	records[0]=a006_test_hmm_wire_record(10,7,1)
	records[1]=a006_test_curv_wire_record(11,7,2)
	records[2]=A006_V2_Record{seq=12,kind=A006_V2_KIND_RETRACTION,stratum_id=7,cluster_id=1,body_len=8}
	a006_put_u64(records[2].body[:],0,10)
	zero:[32]u8
	built:=a006_v2_build_cold_image(records[:],1,0,zero,zero,1024)
	if !testing.expect(t,built.status==.Ok,"mixed cryptographic tamper fixture builds") do return
	defer delete(built.bytes)
	chunk:=FILE_HEADER_BYTES+ENVELOPE_BYTES+CHUNK_HEADER_BYTES
	curvature_start:=chunk+44
	retraction_start:=curvature_start+52
	offsets:=[7]int{
		chunk+14, // HMM stratum id
		chunk+16, // HMM cluster id
		chunk+A006_V2_RECORD_HEADER_BYTES+8, // HMM likelihood
		curvature_start+A006_V2_RECORD_HEADER_BYTES+8, // curvature y
		curvature_start+A006_V2_RECORD_HEADER_BYTES+16, // curvature x[0]
		retraction_start+A006_V2_RECORD_HEADER_BYTES, // target sequence
		retraction_start+14, // retraction stratum id
	}
	all_bound:=true
	for offset in offsets {
		old:=built.bytes[offset]
		built.bytes[offset]=old~1
		status:=a006_v2_validate_cold_image(built.bytes,.Read_Only_Summary,0,zero).status
		if status!=.Chunk_Digest_Mismatch do all_bound=false
		built.bytes[offset]=old
	}
	testing.expect(t,all_bound,"one-bit HMM, curvature, stratum, cluster, and retraction-target changes all fail the committed chunk digest")
}
