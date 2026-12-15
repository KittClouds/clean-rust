from pathlib import Path
p=Path('src/numerical.rs')
s=Path('../orraenix-r01/src/numerical.rs').read_text()
s=s.replace('    generations: std', '    #[serde(default)]\n    hall: Vec<PinnedGeneration>,\n    generations: std')
s=s.replace('        let started = Instant::now();','''        let domain:String=arg(args,"domain")?;
        let actor=self.actor(&domain)?;
        let mut vector=None;
        if domain!="foxglove" || self.config.first_breath.as_ref().is_none_or(|c|c.hall.is_empty()){
            return self.one_store(args,None,&mut vector);
        }
        let cfg=self.config.first_breath.as_ref().unwrap();
        let pins=cfg.hall.clone();
        let set=cfg.generations.get("foxglove").ok_or("missing Hall set")?;
        let requested:RequestedGeneration=arg(args,"generation")?;
        let mut hash=Sha256::new();
        if pins.len()!=8 {return Err("invalid Hall partition count".into())}
        for pin in &pins {
            if pin.space_id!=set.space_id || pin.profile!=set.profile || pin.store_path.is_none(){return Err("incompatible Hall partition".into())}
            hash.update(format!("{}\\n{}\\n{}\\n",pin.resource_id,pin.revision_id,pin.generation_id));
        }
        if format!("{:x}",hash.finalize())!=set.generation_id{return Err("Hall set identity mismatch".into())}
        if requested.generation_id!=set.generation_id || requested.resource_id!=set.resource_id || requested.revision_id!=set.revision_id{
            return Ok(json!({"status":"stale","stage":"generation_binding","complete":false}));
        }
        let started=Instant::now();
        let k:usize=arg(args,"top_k")?;
        let include=opt::<bool>(args,"include_source")?.unwrap_or(false);
        let cap=opt::<usize>(args,"max_source_bytes")?.unwrap_or(4096);
        if cap>MAX_RETURNED_SOURCE_BYTES{return Err("max_source_bytes exceeds 16384".into())}
        let mut sub=args.clone();
        sub["include_source"]=json!(false);
        let mut hits=Vec::new();
        let mut parts=Vec::new();
        let mut omitted=0u64;
        let mut verified=0u64;
        for pin in pins{
            sub["generation"]=json!({"generation_id":pin.generation_id,"resource_id":pin.resource_id,"revision_id":pin.revision_id});
            let mut reply=self.one_store(&sub,Some(pin),&mut vector)?;
            if !matches!(reply["status"].as_str(),Some("complete"|"partial")){return Ok(json!({"status":"unavailable","stage":"hall_partition","complete":false,"failure":reply}))}
            omitted+=reply["omissions"].as_u64().unwrap_or(0);
            verified+=reply["resolved_bytes_verified"].as_u64().unwrap_or(0);
            for mut item in reply["hits"].as_array_mut().ok_or("missing results")?.drain(..){
                if item["status"]!="resolved"{continue}
                item["partition_generation"]=sub["generation"]["generation_id"].clone();
                item["partition_rank"]=item["rank"].clone();
                hits.push(item);
            }
            if reply["acquisition"]["score_direction"]!="higher_is_better"{return Err("incompatible score direction".into())}
            parts.push(json!({"generation":sub["generation"],"release":reply["release"],"acquisition":reply["acquisition"]}));
        }
        // Stable sort preserves book order and native rank on equal scores.
        hits.sort_by(|a,b|b["score"].as_f64().partial_cmp(&a["score"].as_f64()).unwrap());
        hits.truncate(k);
        let mut bytes=0;
        for (i,h) in hits.iter_mut().enumerate(){
            let r:RecordRef=serde_json::from_value(h["source"].clone())?;
            if !self.db.inspect_record(&actor,&r)?.is_current{return Err("stale Hall hit".into())}
            h["rank"]=json!(i+1);
            if include{
                let start=h["start_byte"].as_u64().ok_or("missing start")? as usize;
                let end=h["end_byte"].as_u64().ok_or("missing end")? as usize;
                let len=end.checked_sub(start).ok_or("invalid interval")?;
                if len>cap-bytes{omitted+=1;h["source_status"]=json!("budget_exhausted");continue}
                let row=self.db.get_revision(&orraea_foundation::RevisionRef::new(r.key.physical_id(),r.revision_id))?;
                let data=row.payload.get(start..end).ok_or("invalid source range")?;
                if format!("{:x}",Sha256::digest(data))!=h["evidence_sha256"]{return Err("source digest mismatch".into())}
                h["source_text"]=json!(std::str::from_utf8(data)?);
                bytes+=len;
            }
        }
        Ok(json!({"schema":"orraenix.numerical_search/hall-v1","generation":requested,"status":if omitted==0{"complete"}else{"partial"},"complete":omitted==0,"hits":hits,"partitions":parts,"omissions":omitted,"source_bytes_returned":bytes,"resolved_bytes_verified":verified,"work_ms":started.elapsed().as_millis(),"release":{"partitions":8,"database_changed":false},"limitations":["Approximate acquisition or exact refinement within each partition shortlist. No exhaustive ranking claim. Depth and 64 KiB resolution cap apply per partition."]}))
    }
    fn one_store(&mut self,args:&Value,partition:Option<PinnedGeneration>,vector:&mut Option<Vec<f32>>)->Outcome<Value>{
        let started = Instant::now();''')
s=s.replace('let Some(pinned) = config.generations.get(&domain).cloned()', 'let Some(pinned) = partition.or_else(||config.generations.get(&domain).cloned())')
s=s.replace('let query_vector = match plug.embed_query(&query) {','let query_vector = if let Some(v)=vector.as_ref(){v.clone()}else{match plug.embed_query(&query) {').replace('Ok(vector) => vector,','Ok(v) => {*vector=Some(v.clone());v},').replace('        };\n\n        let profile = match pinned','        }};\n\n        let profile = match pinned')
p.write_text(s)
