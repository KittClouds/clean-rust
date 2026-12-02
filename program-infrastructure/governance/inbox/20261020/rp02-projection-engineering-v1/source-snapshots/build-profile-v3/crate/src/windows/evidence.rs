//! Host-private token evidence. Never emitted by a consumer process.
use super::*;
use serde::Serialize;
use std::mem::{offset_of,size_of};
#[derive(Clone,Debug,Serialize)]
pub struct SidFact { pub sid:String, pub attributes:u32 }
#[derive(Clone,Debug,Serialize)]
pub struct PrivilegeFact { pub luid_low:u32, pub luid_high:i32, pub attributes:u32, pub enabled:bool }
#[derive(Clone,Debug,Serialize)]
pub struct TokenFacts {
    pub appcontainer_sid:String,
    pub is_appcontainer:bool,
    pub is_lpac:bool,
    pub integrity_rid:u32,
    pub elevated:bool,
    pub capability_count:u32,
    pub groups:Vec<SidFact>,
    pub privileges:Vec<PrivilegeFact>,
}
pub(crate) fn collect(token:HANDLE) -> Result<TokenFacts> {
    fn word(token:HANDLE,class:TOKEN_INFORMATION_CLASS)->Result<u32>{ let raw=acl::token_bytes(token,class)?; Ok(unsafe{*raw.as_ptr().cast::<u32>()}) }
    let package=acl::token_bytes(token,TokenAppContainerSid)?;
    let sid=unsafe{(*package.as_ptr().cast::<TOKEN_APPCONTAINER_INFORMATION>()).TokenAppContainer};
    let label=acl::token_bytes(token,TokenIntegrityLevel)?;
    let label=unsafe{(*label.as_ptr().cast::<TOKEN_MANDATORY_LABEL>()).Label.Sid};
    if label.is_null() || sid.is_null(){return Err(BoundaryError::Token);}
    let count=unsafe{*GetSidSubAuthorityCount(label)};
    if count==0{return Err(BoundaryError::Token);}
    let groups=acl::token_bytes(token,TokenGroups)?;
    let n=unsafe{(*groups.as_ptr().cast::<TOKEN_GROUPS>()).GroupCount} as usize;
    let offset=offset_of!(TOKEN_GROUPS,Groups);
    if n>256 || offset+n*size_of::<SID_AND_ATTRIBUTES>()>groups.len()*size_of::<usize>(){return Err(BoundaryError::Token);}
    let items=unsafe{std::slice::from_raw_parts(groups.as_ptr().cast::<u8>().add(offset).cast::<SID_AND_ATTRIBUTES>(),n)};
    let mut group_facts=Vec::with_capacity(n);
    for group in items{group_facts.push(SidFact{sid:acl::sid_text(group.Sid)?,attributes:group.Attributes});}
    let privileges=acl::token_bytes(token,TokenPrivileges)?;
    let n=unsafe{(*privileges.as_ptr().cast::<TOKEN_PRIVILEGES>()).PrivilegeCount} as usize;
    let offset=offset_of!(TOKEN_PRIVILEGES,Privileges);
    if n>128 || offset+n*size_of::<LUID_AND_ATTRIBUTES>()>privileges.len()*size_of::<usize>(){return Err(BoundaryError::Token);}
    let items=unsafe{std::slice::from_raw_parts(privileges.as_ptr().cast::<u8>().add(offset).cast::<LUID_AND_ATTRIBUTES>(),n)};
    let privileges=items.iter().map(|p|PrivilegeFact{luid_low:p.Luid.LowPart,luid_high:p.Luid.HighPart,attributes:p.Attributes,enabled:p.Attributes & SE_PRIVILEGE_ENABLED !=0}).collect();
    let caps=acl::token_bytes(token,TokenCapabilities)?;
    Ok(TokenFacts{appcontainer_sid:acl::sid_text(sid)?,is_appcontainer:word(token,TokenIsAppContainer)?!=0,is_lpac:word(token,TokenIsLessPrivilegedAppContainer)?!=0,integrity_rid:unsafe{*GetSidSubAuthority(label,u32::from(count-1))},elevated:word(token,TokenElevation)?!=0,capability_count:unsafe{(*caps.as_ptr().cast::<TOKEN_GROUPS>()).GroupCount},groups:group_facts,privileges})
}
