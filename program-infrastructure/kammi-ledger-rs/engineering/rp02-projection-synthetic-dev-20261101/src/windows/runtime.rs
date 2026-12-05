//! Mandatory same-creator-thread debug image-load gate for executing children.
//! Missing image handles, unbound modules and audit failures refuse execution.
use super::*;
use serde::{Deserialize,Serialize};
use std::{io::{Read,Seek,SeekFrom,Write},mem::{size_of,zeroed},os::windows::io::FromRawHandle,time::Instant};
use windows_sys::Win32::{Storage::FileSystem::*,System::{Diagnostics::Debug::*,SystemInformation::GetSystemDirectoryW,Threading::GetCurrentThreadId}};

const MAX_IMAGES:usize=128;
const MAX_IMAGE_BYTES:usize=64*1024*1024;
const MAX_TOTAL_BYTES:u64=512*1024*1024;
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ImageBinding{pub path:String,pub sha256:String,pub bytes:u64}
#[derive(Clone,Debug,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RuntimeAllowlist{pub schema:String,pub images:Vec<ImageBinding>}
fn canonical<T:Serialize>(value:&T)->Result<Vec<u8>>{
    kammi_jcs::canonical(&serde_json::to_value(value).map_err(|_|BoundaryError::Scope)?).map_err(|_|BoundaryError::Scope)
}
pub(crate) fn parse_allowlist(raw:&[u8])->Result<RuntimeAllowlist>{
    if raw.len()>131072{return Err(BoundaryError::Limit);}
    let mut list:RuntimeAllowlist=serde_json::from_slice(raw).map_err(|_|BoundaryError::Scope)?;
    if canonical(&list)?!=raw || list.schema!="RP02_SYNTHETIC_RUNTIME_ALLOWLIST_V1" || list.images.is_empty() || list.images.len()>96{return Err(BoundaryError::Scope);}
    let mut system=vec![0u16;32768];
    let n=unsafe{GetSystemDirectoryW(system.as_mut_ptr(),system.len()as u32)}as usize;
    if n==0 || n>=system.len(){return Err(BoundaryError::Unsupported);}
    let system=String::from_utf16(&system[..n]).map_err(|_|BoundaryError::Scope)?.to_ascii_lowercase();
    for entry in &mut list.images{
        entry.path=entry.path.to_ascii_lowercase();
        let path=Path::new(&entry.path);
        if path.parent()!=Some(Path::new(&system)) || !path.extension().and_then(|x|x.to_str()).is_some_and(|x|x.eq_ignore_ascii_case("dll")) || entry.bytes==0 || entry.bytes>MAX_IMAGE_BYTES as u64 || kammi_jcs::Sha256Id::parse(&entry.sha256).is_err(){return Err(BoundaryError::Scope);}
        let _pin=acl::pin_exact(path,false)?;
    }
    list.images.sort_unstable_by(|a,b|a.path.cmp(&b.path));
    if list.images.windows(2).any(|w|w[0].path==w[1].path){return Err(BoundaryError::Scope);}
    Ok(list)
}
pub(crate) fn read_allowlist(path:&Path)->Result<RuntimeAllowlist>{
    let file=acl::open_exact_read(path)?;
    let mut raw=Vec::new();file.take(131073).read_to_end(&mut raw).map_err(|_|BoundaryError::Io)?;
    parse_allowlist(&raw)
}
fn image_from_handle(raw:HANDLE)->Result<(ImageBinding,fs::File,fs::File,u32)>{
    let handle=Handle::checked(raw).map_err(|_|BoundaryError::Launch)?;
    let mut tag:FILE_ATTRIBUTE_TAG_INFO=unsafe{zeroed()};
    if unsafe{GetFileInformationByHandleEx(handle.0,FileAttributeTagInfo,(&mut tag as *mut FILE_ATTRIBUTE_TAG_INFO).cast(),size_of::<FILE_ATTRIBUTE_TAG_INFO>()as u32)}==0 || tag.FileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DIRECTORY)!=0{return Err(BoundaryError::Path);}
    let mut name=vec![0u16;32768];
    let n=unsafe{GetFinalPathNameByHandleW(handle.0,name.as_mut_ptr(),name.len()as u32,FILE_NAME_NORMALIZED|VOLUME_NAME_DOS)}as usize;
    if n==0 || n>=name.len(){return Err(BoundaryError::Path);}
    let name=String::from_utf16(&name[..n]).map_err(|_|BoundaryError::Path)?;
    let path=name.strip_prefix(r"\\?\").ok_or(BoundaryError::Path)?.to_ascii_lowercase();
    let mut length=0i64;
    if unsafe{GetFileSizeEx(handle.0,&mut length)}==0 || length<=0 || length>MAX_IMAGE_BYTES as i64{return Err(BoundaryError::Limit);}
    let raw=handle.0;std::mem::forget(handle);
    let mut file=unsafe{fs::File::from_raw_handle(raw)};
    let pin=acl::open_exact_read(Path::new(&path))?;
    same_file(&file,&pin)?; // deny-write pin acquired BEFORE actual-handle hash
    file.seek(SeekFrom::Start(0)).map_err(|_|BoundaryError::Io)?;
    let mut bytes=Vec::with_capacity(length as usize);
    (&mut file).take(length as u64+1).read_to_end(&mut bytes).map_err(|_|BoundaryError::Io)?;
    if bytes.len()!=length as usize{return Err(BoundaryError::Io);}
    let image_size=pe_image_size(&bytes)?;
    Ok((ImageBinding{path,sha256:kammi_jcs::raw_id(&bytes).to_string(),bytes:length as u64},file,pin,image_size))
}
fn receipt(root:&Path,pid:u32,index:usize,value:&serde_json::Value)->Result<()> {
    let path=root.join(format!("runtime-evidence-{pid}-{index:04}.json"));
    let mut file=fs::OpenOptions::new().create_new(true).write(true).open(path).map_err(|_|BoundaryError::Io)?;
    file.write_all(&canonical(value)?).and_then(|_|file.sync_all()).map_err(|_|BoundaryError::Io)
}
pub(crate) struct RuntimeAudit{
    root:PathBuf,pid:u32,creator_thread:u32,allowlist:RuntimeAllowlist,exe:ImageBinding,events:usize,images:usize,total:u64,created:bool,breakpoint_seen:bool,pins:Vec<fs::File>,pending_thread:Option<u32>,union:Vec<ImageBinding>,ntdll_range:Option<(usize,usize)>,
}
impl RuntimeAudit{
    pub fn new(root:&Path,pid:u32,allowlist:RuntimeAllowlist,exe:ImageBinding)->Self{Self{root:root.into(),pid,creator_thread:unsafe{GetCurrentThreadId()},allowlist,exe,events:0,images:0,total:0,created:false,breakpoint_seen:false,pins:Vec::new(),pending_thread:None,union:Vec::new(),ntdll_range:None}}
    pub fn run_to_exit(&mut self,deadline:Instant)->Result<u32>{
        if unsafe{GetCurrentThreadId()}!=self.creator_thread{return Err(BoundaryError::Launch);}
        loop{
            if self.events>=1024 || Instant::now()>=deadline{return Err(BoundaryError::Limit);}
            let mut event:DEBUG_EVENT=unsafe{zeroed()};
            let timeout=deadline.saturating_duration_since(Instant::now()).as_millis().min(250)as u32;
            if unsafe{WaitForDebugEventEx(&mut event,timeout)}==0{
                if unsafe{GetLastError()}==ERROR_SEM_TIMEOUT{continue;}return Err(BoundaryError::Launch);
            }
            self.events+=1; eprintln!("SYNTHETIC_DEBUG_EVENT index={} code={}", self.events, event.dwDebugEventCode);
            if event.dwProcessId!=self.pid{return Err(BoundaryError::Launch);}
            self.pending_thread=Some(event.dwThreadId);
            let mut continuation=DBG_CONTINUE;let mut exit=None;
            match event.dwDebugEventCode{
                CREATE_PROCESS_DEBUG_EVENT|LOAD_DLL_DEBUG_EVENT=>{
                    let is_main=event.dwDebugEventCode==CREATE_PROCESS_DEBUG_EVENT;
                    let raw=unsafe{if is_main{event.u.CreateProcessInfo.hFile}else{event.u.LoadDll.hFile}};
                    let (actual,event_file,pin,image_size)=image_from_handle(raw)?;
                    self.images+=1;self.total=self.total.checked_add(actual.bytes).ok_or(BoundaryError::Limit)?;
                    let bound=if is_main{!self.created && actual==self.exe}else{self.created && self.allowlist.images.iter().any(|e|e==&actual)};
                    let accepted=bound && self.images<=MAX_IMAGES && self.total<=MAX_TOTAL_BYTES;
                    receipt(&self.root,self.pid,self.events,&serde_json::json!({"schema":"RP02_PRIVATE_RUNTIME_IMAGE_EVENT_V1","process_id":self.pid,"event_index":self.events,"event":if is_main{"CREATE_PROCESS"}else{"LOAD_DLL"},"actual_image":actual,"allowlist_bound":accepted,"continue_permitted":accepted}))?;
                    if !accepted{return Err(BoundaryError::Launch);}
                    // Reopen with deny-write sharing, prove the exact same file
                    // identity as the actual event handle, and pin until exit.
                    self.pins.push(pin);self.pins.push(event_file);
                    if !is_main && Path::new(&actual.path).file_name().and_then(|n|n.to_str())==Some("ntdll.dll"){
                        let base=unsafe{event.u.LoadDll.lpBaseOfDll}as usize;
                        self.ntdll_range=Some((base,base.checked_add(image_size as usize).ok_or(BoundaryError::Limit)?));
                    }
                    if !self.union.contains(&actual){self.union.push(actual);}
                    if is_main{self.created=true;}
                },
                EXCEPTION_DEBUG_EVENT=>{
                    let exception=unsafe{event.u.Exception}; eprintln!("SYNTHETIC_DEBUG_EXCEPTION code={:#x} first_chance={}", exception.ExceptionRecord.ExceptionCode, exception.dwFirstChance);
                    let address=exception.ExceptionRecord.ExceptionAddress as usize;
                    if self.created && exception.ExceptionRecord.ExceptionCode==EXCEPTION_BREAKPOINT && exception.dwFirstChance==1 && !self.breakpoint_seen && self.ntdll_range.is_some_and(|(start,end)|address>=start && address<end){
                        self.breakpoint_seen=true;
                        receipt(&self.root,self.pid,self.events,&serde_json::json!({"schema":"RP02_PRIVATE_RUNTIME_DEBUG_EVENT_V1","process_id":self.pid,"event_index":self.events,"code":"INITIAL_FIRST_CHANCE_NTDLL_BREAKPOINT","continue_permitted":true}))?;
                    }else if exception.ExceptionRecord.ExceptionCode==0x6a6 && exception.dwFirstChance==1 {
                        // Let Windows deliver this known first-chance RPC error
                        // to the child handler; never claim we handled it.
                        continuation=DBG_EXCEPTION_NOT_HANDLED;
                    }else{return Err(BoundaryError::Launch);}
                },
                EXIT_PROCESS_DEBUG_EVENT=>{let code=unsafe{event.u.ExitProcess.dwExitCode}; eprintln!("SYNTHETIC_DEBUG_EXIT {:#x}",code); exit=Some(code);},
                CREATE_THREAD_DEBUG_EVENT|EXIT_THREAD_DEBUG_EVENT|UNLOAD_DLL_DEBUG_EVENT=>{},
                // Debug strings are never read or serialized. They cannot carry
                // source or credentials into broker diagnostics.
                OUTPUT_DEBUG_STRING_EVENT=>{},
                _=>return Err(BoundaryError::Launch),
            }
            if unsafe{ContinueDebugEvent(event.dwProcessId,event.dwThreadId,continuation)}==0{return Err(BoundaryError::Launch);}
            self.pending_thread=None;
            if let Some(exit)=exit{
                if !self.created || self.images==0{return Err(BoundaryError::Launch);}
                receipt(&self.root,self.pid,self.events+1,&serde_json::json!({"schema":"RP02_PRIVATE_RUNTIME_CLOSURE_V1","process_id":self.pid,"image_count":self.images,"image_bytes":self.total,"actual_module_union":self.union,"code":if exit==0{"RUNTIME_CLOSURE_COMPLETE"}else{"RUNTIME_CHILD_FAILED"},"exit_code":exit}))?;
                return Ok(exit);
            }
        }
    }
    pub fn record_refusal(&self,error:BoundaryError){
        let _=receipt(&self.root,self.pid,self.events+2,&serde_json::json!({"schema":"RP02_PRIVATE_RUNTIME_REFUSAL_V1","process_id":self.pid,"code":error.code(),"security_result_accepted":false,"owned_job_termination_required":true}));
    }
    /// Cleanup only after TerminateJobObject: never resumes an unbound workload.
    pub fn drain_terminated(&mut self){
        if unsafe{GetCurrentThreadId()}!=self.creator_thread{return;}
        if let Some(thread)=self.pending_thread.take(){unsafe{ContinueDebugEvent(self.pid,thread,DBG_CONTINUE);}}
        let end=Instant::now()+std::time::Duration::from_millis(1500);
        for _ in 0..128{
            if Instant::now()>=end{return;}
            let mut event:DEBUG_EVENT=unsafe{zeroed()};
            if unsafe{WaitForDebugEventEx(&mut event,25)}==0{continue;}
            if event.dwProcessId!=self.pid{return;}
            if event.dwDebugEventCode==CREATE_PROCESS_DEBUG_EVENT{let h=unsafe{event.u.CreateProcessInfo.hFile};if !h.is_null(){unsafe{CloseHandle(h);}}}
            if event.dwDebugEventCode==LOAD_DLL_DEBUG_EVENT{let h=unsafe{event.u.LoadDll.hFile};if !h.is_null(){unsafe{CloseHandle(h);}}}
            unsafe{ContinueDebugEvent(self.pid,event.dwThreadId,DBG_CONTINUE);}
            if event.dwDebugEventCode==EXIT_PROCESS_DEBUG_EVENT{return;}
        }
    }
}
fn same_file(left:&fs::File,right:&fs::File)->Result<()>{
    use std::os::windows::io::AsRawHandle;
    let mut a:BY_HANDLE_FILE_INFORMATION=unsafe{zeroed()};let mut b:BY_HANDLE_FILE_INFORMATION=unsafe{zeroed()};
    if unsafe{GetFileInformationByHandle(left.as_raw_handle(),&mut a)}==0 || unsafe{GetFileInformationByHandle(right.as_raw_handle(),&mut b)}==0 || (a.dwVolumeSerialNumber,a.nFileIndexHigh,a.nFileIndexLow)!=(b.dwVolumeSerialNumber,b.nFileIndexHigh,b.nFileIndexLow){return Err(BoundaryError::Path);}Ok(())
}
pub(crate) fn executable_binding(path:&Path)->Result<ImageBinding>{
    use std::os::windows::io::IntoRawHandle;
    let file=acl::open_exact_read(path)?;image_from_handle(file.into_raw_handle()).map(|(binding,_,_,_)|binding)
}
fn pe_image_size(bytes:&[u8])->Result<u32>{
    let word=|at:usize|->Result<u32>{let data=bytes.get(at..at.checked_add(4).ok_or(BoundaryError::Path)?).ok_or(BoundaryError::Path)?;Ok(u32::from_le_bytes(data.try_into().map_err(|_|BoundaryError::Path)?))};
    if bytes.get(..2)!=Some(b"MZ".as_slice()){return Err(BoundaryError::Path);}
    let pe=word(0x3c)?as usize;
    if bytes.get(pe..pe.checked_add(4).ok_or(BoundaryError::Path)?)!=Some(b"PE\0\0".as_slice()){return Err(BoundaryError::Path);}
    let image=word(pe.checked_add(24+56).ok_or(BoundaryError::Path)?)?;
    if image==0 || image>512*1024*1024{return Err(BoundaryError::Limit);}Ok(image)
}
