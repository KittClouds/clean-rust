//! Documented one-bit AccessCheck proof on each actual token, never a kernel LPAC bit.
//! https://learn.microsoft.com/windows/win32/api/securitybaseapi/nf-securitybaseapi-accesscheck
use super::*;
use super::{evidence::{RequiredFacts,TokenFacts},token::TokenBuffer};
use serde::Serialize;
use std::mem::{offset_of,size_of};
use windows_sys::Win32::{Security::Authorization::*,System::Threading::*};
const WRONG_SID:&str="S-1-15-2-4000000001-4000000002-4000000003-4000000004-4000000005-4000000006-4000000007";
const EXPECTED:[bool;5]=[false,false,true,false,false];

#[derive(Clone,Debug,Serialize)]
pub struct AccessRow{
    pub descriptor_code:u32,pub api_ok:bool,pub api_win32:u32,pub decision_win32:u32,
    pub access_allowed:bool,pub expected_allowed:bool,pub desired_mask:u32,pub granted_mask:u32,
    pub dacl_present_nonnull:bool,pub empty_dacl:bool,pub privilege_bytes:u32,
    pub privilege_layout_valid:bool,pub privileges_used_count:u32,pub row_passed:bool,
}
struct Descriptor(PSECURITY_DESCRIPTOR);
impl Drop for Descriptor{fn drop(&mut self){unsafe{LocalFree(self.0);}}}
struct ParsedSid(PSID);
impl ParsedSid{
    fn parse(text:&str)->Result<Self>{
        let text=wide(text)?;let mut sid=ptr::null_mut();
        if unsafe{ConvertStringSidToSidW(text.as_ptr(),&mut sid)}==0 || sid.is_null(){return Err(BoundaryError::AccessApi);}
        let sid=Self(sid);if unsafe{IsValidSid(sid.0)}==0{return Err(BoundaryError::Token);}Ok(sid)
    }
}
impl Drop for ParsedSid{fn drop(&mut self){unsafe{LocalFree(self.0);}}}

fn descriptor_text(admin:&str,package:&str,index:usize)->Result<String>{
    let suffix=match index{0=>"".to_owned(),1=>"(A;;0x1;;;S-1-15-2-1)".to_owned(),
        2=>format!("(A;;0x1;;;{package})"),3=>format!("(A;;0x1;;;{WRONG_SID})"),
        4=>return Ok(format!("O:{admin}G:{admin}D:P")),_=>return Err(BoundaryError::Scope)};
    Ok(format!("O:{admin}G:{admin}D:P(A;;0x1;;;WD){suffix}"))
}
fn descriptor(admin:&str,package:&str,index:usize,owner:PSID)->Result<Descriptor>{
    let text=wide(descriptor_text(admin,package,index)?)?;let mut sd=ptr::null_mut();
    if unsafe{ConvertStringSecurityDescriptorToSecurityDescriptorW(text.as_ptr(),1,&mut sd,ptr::null_mut())}==0 || sd.is_null(){return Err(BoundaryError::AccessApi);}
    let sd=Descriptor(sd);let mut present=0;let mut defaulted=0;let mut dacl=ptr::null_mut();
    if unsafe{IsValidSecurityDescriptor(sd.0)}==0{return Err(BoundaryError::AccessSemantics);}
    if unsafe{GetSecurityDescriptorDacl(sd.0,&mut present,&mut dacl,&mut defaulted)}==0{return Err(BoundaryError::AccessApi);}
    if present!=1 || dacl.is_null(){return Err(BoundaryError::AccessSemantics);}
    let mut actual_owner=ptr::null_mut();let mut group=ptr::null_mut();
    if unsafe{GetSecurityDescriptorOwner(sd.0,&mut actual_owner,&mut defaulted)}==0
        || unsafe{GetSecurityDescriptorGroup(sd.0,&mut group,&mut defaulted)}==0{return Err(BoundaryError::AccessApi);}
    if actual_owner.is_null() || group.is_null() || unsafe{IsValidSid(actual_owner)}==0 || unsafe{IsValidSid(group)}==0
        || unsafe{EqualSid(actual_owner,owner)}==0 || unsafe{EqualSid(group,owner)}==0{return Err(BoundaryError::AccessSemantics);}
    let mut info:ACL_SIZE_INFORMATION=unsafe{std::mem::zeroed()};
    if unsafe{GetAclInformation(dacl,(&mut info as *mut ACL_SIZE_INFORMATION).cast(),size_of::<ACL_SIZE_INFORMATION>() as u32,AclSizeInformation)}==0{return Err(BoundaryError::AccessApi);}
    let expected=match index{0=>1,1..=3=>2,4=>0,_=>return Err(BoundaryError::Scope)};
    if info.AceCount!=expected{return Err(BoundaryError::AccessSemantics);}
    Ok(sd)
}
fn row_passed(api:bool,decision:i32,granted:u32,expected:bool,bytes:usize,count:u32)->bool{
    api && (decision==0 || decision==1) && (decision!=0)==expected && granted==u32::from(expected)
        && (8..=4096).contains(&bytes) && count==0
}
fn matrix(token:HANDLE,admin:&str,package:&str)->Result<[AccessRow;5]>{
    let owner=ParsedSid::parse(admin)?;let expected=ParsedSid::parse(package)?;let wrong=ParsedSid::parse(WRONG_SID)?;
    if unsafe{EqualSid(expected.0,wrong.0)}!=0{return Err(BoundaryError::AccessSemantics);}
    let mut rows=Vec::with_capacity(5);
    let mapping=GENERIC_MAPPING{GenericRead:1,GenericWrite:1,GenericExecute:1,GenericAll:1};
    let mut privilege_buffer=[0usize;4096/size_of::<usize>()];
    for (index,expected_allowed) in EXPECTED.into_iter().enumerate(){
        let sd=descriptor(admin,package,index,owner.0)?;
        let mut desired=1;unsafe{MapGenericMask(&mut desired,&mapping);}
        if desired!=1{return Err(BoundaryError::AccessSemantics);}
        privilege_buffer.fill(0);let mut bytes=4096u32;let mut granted=0u32;let mut decision=0i32;
        unsafe{SetLastError(0);}
        let ok=unsafe{AccessCheck(sd.0,token,desired,&mapping,privilege_buffer.as_mut_ptr().cast(),&mut bytes,&mut granted,&mut decision)};
        let status=unsafe{GetLastError()};
        if ok==0{return Err(BoundaryError::AccessApi);}
        let count=if (8..=4096).contains(&bytes){unsafe{privilege_buffer.as_ptr().cast::<u32>().read()}}else{return Err(BoundaryError::AccessSemantics);};
        let extent=(count as usize).checked_mul(size_of::<LUID_AND_ATTRIBUTES>())
            .and_then(|n|offset_of!(PRIVILEGE_SET,Privilege).checked_add(n)).ok_or(BoundaryError::AccessSemantics)?;
        let layout=count<=128 && extent<=bytes as usize;
        let passed=layout && row_passed(true,decision,granted,expected_allowed,bytes as usize,count);
        rows.push(AccessRow{descriptor_code:index as u32+1,api_ok:true,api_win32:0,
            decision_win32:if decision==0{status}else{0},access_allowed:decision!=0,expected_allowed,
            desired_mask:1,granted_mask:granted,dacl_present_nonnull:true,empty_dacl:index==4,
            privilege_bytes:bytes,privilege_layout_valid:layout,privileges_used_count:count,row_passed:passed});
        if !passed{return Err(BoundaryError::AccessSemantics);}
    }
    rows.try_into().map_err(|_|BoundaryError::AccessSemantics)
}
fn required(facts:&RequiredFacts,package:&str,user:&str)->Result<()>{
    if facts.user_sid!=user || facts.appcontainer_sid!=package || !facts.is_appcontainer || !facts.has_restrictions
        || facts.elevated || facts.capability_count!=0 || facts.integrity_rid>4096{return Err(BoundaryError::Token);}Ok(())
}
pub(super) fn validate_process(process:HANDLE,package:&str,user:&str)->Result<TokenFacts>{
    let mut primary=ptr::null_mut();
    if unsafe{OpenProcessToken(process,TOKEN_QUERY|TOKEN_DUPLICATE,&mut primary)}==0{return Err(BoundaryError::AccessApi);}
    let primary=Handle::checked(primary).map_err(|_|BoundaryError::Token)?;
    if TokenBuffer::query(primary.0,TokenType)?.scalar32()?!=TokenPrimary as u32{return Err(BoundaryError::Token);}
    let original=evidence::collect(primary.0)?;required(&original,package,user)?;
    let mut duplicate=ptr::null_mut();
    // Query-only duplicate, SecurityImpersonation=2, TokenImpersonation=2, no impersonation
    // assignment or privilege adjustment. NULL attributes creates a noninherited handle.
    if unsafe{DuplicateTokenEx(primary.0,TOKEN_QUERY,ptr::null(),SecurityImpersonation,TokenImpersonation,&mut duplicate)}==0{return Err(BoundaryError::AccessApi);}
    let duplicate=Handle::checked(duplicate).map_err(|_|BoundaryError::Token)?;
    if TokenBuffer::query(duplicate.0,TokenType)?.scalar32()?!=TokenImpersonation as u32
        || TokenBuffer::query(duplicate.0,TokenImpersonationLevel)?.scalar32()?!=SecurityImpersonation as u32{return Err(BoundaryError::Token);}
    let impersonation=evidence::collect(duplicate.0)?;required(&impersonation,package,user)?;
    if original!=impersonation{return Err(BoundaryError::Token);}
    let rows=matrix(duplicate.0,user,package)?;
    Ok(TokenFacts{primary:original,impersonation,primary_duplicate_consistent:true,
        lpac_access_semantics_verified:true,kernel_class46_status_proven:false,
        primary_query_duplicate_opened:true,query_only_duplicate_created:true,
        primary_token_type:TokenPrimary as u32,duplicate_token_type:TokenImpersonation as u32,
        duplicate_impersonation_level:SecurityImpersonation as u32,access_matrix:rows})
}

#[cfg(test)]
mod structural{
    use super::*;
    #[test]fn api_success_and_denial_are_distinct(){
        assert!(!row_passed(false,0,0,false,8,0));assert!(!row_passed(true,0,1,false,8,0));
        assert!(!row_passed(true,1,1,true,8,1));assert!(!row_passed(true,2,1,true,8,0));
        assert!(row_passed(true,0,0,false,8,0));assert!(row_passed(true,1,1,true,8,0));
    }
    #[test]fn matrix_is_fixed_allow_only_single_bit_with_owner_group(){
        let admin="S-1-5-21-1-2-3-1001";let package="S-1-15-2-1-2-3-4-5-6-7";
        for index in 0..5{let text=descriptor_text(admin,package,index).unwrap();
            assert!(text.starts_with(&format!("O:{admin}G:{admin}D:P")));assert!(!text.contains("(D;"));
            assert!(!text.contains("OW") && !text.contains("MAXIMUM_ALLOWED") && !text.contains("GA"));
            assert_eq!(text.matches("(A;;0x1;;;").count(),match index{0=>1,1..=3=>2,_=>0});}
        assert!(descriptor_text(admin,package,5).is_err());assert_eq!(EXPECTED,[false,false,true,false,false]);
    }
}
