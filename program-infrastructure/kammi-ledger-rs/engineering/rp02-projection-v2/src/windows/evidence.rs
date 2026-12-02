//! Returned-length-validated facts; behavioral verification is a separate explicit gate.
use super::*;
use serde::Serialize;
use std::mem::{offset_of,size_of};
use super::token::TokenBuffer;
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub struct SidFact{pub sid:String,pub attributes:u32}
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub struct PrivilegeFact{pub luid_low:u32,pub luid_high:i32,pub attributes:u32,pub enabled:bool}
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub struct RequiredFacts{
    pub user_sid:String,pub appcontainer_sid:String,pub is_appcontainer:bool,
    pub has_restrictions:bool,pub restrictions_returned_bytes:u32,pub integrity_rid:u32,
    pub elevated:bool,pub capability_count:u32,pub groups:Vec<SidFact>,pub privileges:Vec<PrivilegeFact>,
}
#[derive(Clone,Debug,Serialize)]
pub struct TokenFacts{
    #[serde(flatten)]pub primary:RequiredFacts,
    pub impersonation:RequiredFacts,pub primary_duplicate_consistent:bool,
    pub lpac_access_semantics_verified:bool,pub kernel_class46_status_proven:bool,
    pub primary_query_duplicate_opened:bool,pub query_only_duplicate_created:bool,
    pub primary_token_type:u32,pub duplicate_token_type:u32,pub duplicate_impersonation_level:u32,
    pub access_matrix:[super::access::AccessRow;5],
}
pub(crate) fn collect(token:HANDLE)->Result<RequiredFacts>{
    let user=TokenBuffer::query(token,TokenUser)?;
    if user.len()<size_of::<TOKEN_USER>(){return Err(BoundaryError::Token);}
    let user_sid=acl::sid_text(user.sid_at(offset_of!(TOKEN_USER,User)+offset_of!(SID_AND_ATTRIBUTES,Sid))?)?;
    let package=TokenBuffer::query(token,TokenAppContainerSid)?;
    if package.len()<size_of::<TOKEN_APPCONTAINER_INFORMATION>(){return Err(BoundaryError::Token);}
    let package_sid=acl::sid_text(package.sid_at(offset_of!(TOKEN_APPCONTAINER_INFORMATION,TokenAppContainer))?)?;
    let label=TokenBuffer::query(token,TokenIntegrityLevel)?;
    if label.len()<size_of::<TOKEN_MANDATORY_LABEL>(){return Err(BoundaryError::Token);}
    let label_sid=label.sid_at(offset_of!(TOKEN_MANDATORY_LABEL,Label)+offset_of!(SID_AND_ATTRIBUTES,Sid))?;
    let integrity_rid=label.integrity_rid(label_sid)?;
    let groups=TokenBuffer::query(token,TokenGroups)?;let offset=offset_of!(TOKEN_GROUPS,Groups);
    let n=groups.array_count(offset,size_of::<SID_AND_ATTRIBUTES>(),256)?;let mut group_facts=Vec::with_capacity(n);
    for index in 0..n{
        let group=unsafe{groups.read::<SID_AND_ATTRIBUTES>(offset+index*size_of::<SID_AND_ATTRIBUTES>())?};
        group_facts.push(SidFact{sid:acl::sid_text(groups.sid(group.Sid)?)?,attributes:group.Attributes});
    }
    let privileges=TokenBuffer::query(token,TokenPrivileges)?;let offset=offset_of!(TOKEN_PRIVILEGES,Privileges);
    let n=privileges.array_count(offset,size_of::<LUID_AND_ATTRIBUTES>(),128)?;let mut privilege_facts=Vec::with_capacity(n);
    for index in 0..n{
        let p=unsafe{privileges.read::<LUID_AND_ATTRIBUTES>(offset+index*size_of::<LUID_AND_ATTRIBUTES>())?};
        privilege_facts.push(PrivilegeFact{luid_low:p.Luid.LowPart,luid_high:p.Luid.HighPart,attributes:p.Attributes,enabled:p.Attributes & SE_PRIVILEGE_ENABLED!=0});
    }
    let caps=TokenBuffer::query(token,TokenCapabilities)?;
    let capability_count=caps.array_count(offset_of!(TOKEN_GROUPS,Groups),size_of::<SID_AND_ATTRIBUTES>(),256)? as u32;
    if capability_count!=0{return Err(BoundaryError::Token);}
    let appcontainer=TokenBuffer::query(token,TokenIsAppContainer)?.scalar32()?;
    let elevation=TokenBuffer::query(token,TokenElevation)?.scalar32()?;
    let restrictions=TokenBuffer::query(token,TokenHasRestrictions)?;let restricted=restrictions.restrictions()?;
    if appcontainer!=1 || elevation!=0 || restricted!=1 || integrity_rid>4096{return Err(BoundaryError::Token);}
    Ok(RequiredFacts{user_sid,appcontainer_sid:package_sid,is_appcontainer:true,has_restrictions:true,
        restrictions_returned_bytes:restrictions.len() as u32,integrity_rid,elevated:false,capability_count,
        groups:group_facts,privileges:privilege_facts})
}
