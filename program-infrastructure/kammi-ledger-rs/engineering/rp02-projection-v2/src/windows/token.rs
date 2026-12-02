//! Bounded aligned Win32 token queries: allocated capacity is never returned length.
use super::*;
use std::mem::{align_of,size_of};
pub(super) const MAX_TOKEN_BYTES:usize=65_536;
pub(super) struct TokenBuffer{words:Vec<usize>,actual:usize}
impl TokenBuffer{
    fn sized(bytes:usize)->Result<Self>{
        if bytes==0 || bytes>MAX_TOKEN_BYTES{return Err(BoundaryError::Token);}
        Ok(Self{words:vec![0;bytes.div_ceil(size_of::<usize>())],actual:bytes})
    }
    pub fn query(token:HANDLE,class:TOKEN_INFORMATION_CLASS)->Result<Self>{
        // Documented fixed DWORD/enum/TOKEN_ELEVATION results use direct exact-size
        // reads. A NULL sizing probe may return ERROR_BAD_LENGTH for these classes.
        if Self::fixed_size(class).is_some(){return Self::fixed_query(token,class);}
        let mut needed=0u32;unsafe{SetLastError(0);}
        let first=unsafe{GetTokenInformation(token,class,ptr::null_mut(),0,&mut needed)};
        if first!=0 || unsafe{GetLastError()}!=ERROR_INSUFFICIENT_BUFFER{return Err(BoundaryError::Token);}
        let mut buffer=Self::sized(needed as usize)?;let supplied=needed;
        if unsafe{GetTokenInformation(token,class,buffer.words.as_mut_ptr().cast(),supplied,&mut needed)}==0{return Err(BoundaryError::Token);}
        buffer.set_actual(needed as usize,supplied as usize)?;Ok(buffer)
    }
    fn fixed_size(class:TOKEN_INFORMATION_CLASS)->Option<usize>{
        if class==TokenElevation{Some(size_of::<TOKEN_ELEVATION>())}
        else if class==TokenType || class==TokenImpersonationLevel || class==TokenIsAppContainer{Some(size_of::<u32>())}
        else{None}
    }
    fn fixed_query(token:HANDLE,class:TOKEN_INFORMATION_CLASS)->Result<Self>{
        let expected=Self::fixed_size(class).ok_or(BoundaryError::Token)?;
        let mut buffer=Self::sized(expected)?;
        let mut returned=0u32;
        if unsafe{GetTokenInformation(token,class,buffer.words.as_mut_ptr().cast(),expected as u32,&mut returned)}==0{return Err(BoundaryError::Token);}
        buffer.set_exact_actual(returned as usize,expected)?;
        // Validate the scalar representation as well as the exact returned structure.
        buffer.scalar32()?;Ok(buffer)
    }
    fn set_exact_actual(&mut self,actual:usize,expected:usize)->Result<()>{
        if actual!=expected{return Err(BoundaryError::Token);}
        self.set_actual(actual,expected)
    }
    fn set_actual(&mut self,actual:usize,supplied:usize)->Result<()>{
        if actual==0 || actual>supplied || supplied>self.words.len()*size_of::<usize>(){return Err(BoundaryError::Token);}
        self.actual=actual;Ok(())
    }
    pub fn len(&self)->usize{self.actual}
    pub fn bytes(&self)->&[u8]{unsafe{std::slice::from_raw_parts(self.words.as_ptr().cast(),self.actual)}}
    /// Safety: T is a Win32 POD containing only integers/raw pointers, never references,
    /// Rust bools or enums. Its complete representation must be valid for arbitrary bytes.
    pub unsafe fn read<T:Copy>(&self,offset:usize)->Result<T>{
        let end=offset.checked_add(size_of::<T>()).ok_or(BoundaryError::Token)?;
        if end>self.actual{return Err(BoundaryError::Token);}
        Ok(unsafe{self.words.as_ptr().cast::<u8>().add(offset).cast::<T>().read_unaligned()})
    }
    pub fn scalar32(&self)->Result<u32>{if self.actual!=4{return Err(BoundaryError::Token);}unsafe{self.read(0)}}
    pub fn restrictions(&self)->Result<u32>{match self.actual{1=>Ok(u32::from(self.bytes()[0])),4=>self.scalar32(),_=>Err(BoundaryError::Token)}}
    pub fn array_count(&self,offset:usize,item_size:usize,max:usize)->Result<usize>{
        let count=unsafe{self.read::<u32>(0)?} as usize;
        if count>max{return Err(BoundaryError::Token);}
        let end=count.checked_mul(item_size).and_then(|n|offset.checked_add(n)).ok_or(BoundaryError::Token)?;
        if count!=0 && end>self.actual{return Err(BoundaryError::Token);}Ok(count)
    }
    /// Validate SID header and full extent before allowing any Windows SID API to read it.
    pub fn sid(&self,sid:PSID)->Result<PSID>{
        let base=self.words.as_ptr() as usize;let address=sid as usize;
        let offset=address.checked_sub(base).ok_or(BoundaryError::Token)?;
        if address%align_of::<u32>()!=0 || offset.checked_add(8).is_none_or(|end|end>self.actual){return Err(BoundaryError::Token);}
        let bytes=self.bytes();let count=bytes[offset+1] as usize;
        if bytes[offset]!=1 || count>15 || offset+8+4*count>self.actual{return Err(BoundaryError::Token);}
        if unsafe{IsValidSid(sid)}==0 || unsafe{GetLengthSid(sid)} as usize!=8+4*count{return Err(BoundaryError::Token);}Ok(sid)
    }
    pub fn sid_at(&self,offset:usize)->Result<PSID>{self.sid(unsafe{self.read::<PSID>(offset)?})}
    pub fn integrity_rid(&self,sid:PSID)->Result<u32>{
        let sid=self.sid(sid)?;let offset=sid as usize-self.words.as_ptr() as usize;
        let count=self.bytes()[offset+1] as usize;if count==0{return Err(BoundaryError::Token);}
        unsafe{self.read(offset+8+4*(count-1))}
    }
}
#[cfg(test)]
mod structural{
    use super::*;
    fn buffer(bytes:&[u8])->TokenBuffer{let mut b=TokenBuffer::sized(bytes.len()).unwrap();unsafe{ptr::copy_nonoverlapping(bytes.as_ptr(),b.words.as_mut_ptr().cast(),bytes.len());}b}
    #[test]fn actual_length_controls_scalar_reads(){
        let b=buffer(&[1]);assert_eq!(b.restrictions().unwrap(),1);assert!(b.scalar32().is_err());assert!(unsafe{b.read::<u32>(0)}.is_err());
        for bytes in [&[1,0][..],&[1,0,0][..],&[1,0,0,0,0][..]]{assert!(buffer(bytes).restrictions().is_err());}
        assert_eq!(buffer(&[1,0,0,0]).restrictions().unwrap(),1);
    }
    #[test]fn size_and_count_bounds_refuse(){
        let mut b=TokenBuffer::sized(9).unwrap();assert!(b.set_actual(10,9).is_err());assert!(b.set_actual(0,9).is_err());assert!(TokenBuffer::sized(MAX_TOKEN_BYTES+1).is_err());
        let b=buffer(&[2,0,0,0,0,0,0,0]);assert!(b.array_count(8,16,256).is_err());assert!(b.array_count(8,usize::MAX,256).is_err());assert!(b.array_count(8,16,1).is_err());
    }
    #[test]fn fixed_structure_requires_exact_returned_length(){
        for class in [TokenType,TokenImpersonationLevel,TokenIsAppContainer,TokenElevation]{
            let expected=TokenBuffer::fixed_size(class).unwrap();assert_eq!(expected,4);
            let mut b=TokenBuffer::sized(expected).unwrap();
            for returned in [0,1,2,3,5,8]{assert!(b.set_exact_actual(returned,expected).is_err());}
            b.set_exact_actual(expected,expected).unwrap();assert_eq!(b.len(),expected);assert_eq!(b.scalar32().unwrap(),0);
        }
        for class in [TokenHasRestrictions,TokenUser,TokenGroups,TokenPrivileges,TokenCapabilities,TokenAppContainerSid,TokenIntegrityLevel]{
            assert_eq!(TokenBuffer::fixed_size(class),None);
        }
    }
    #[test]fn sid_headers_cannot_escape_actual_extent(){
        let b=buffer(&[1,2,0,0,0,0,0,0]);assert!(b.sid(b.words.as_ptr() as PSID).is_err());assert!(b.sid(ptr::null_mut()).is_err());
        assert!(b.sid((b.words.as_ptr() as usize+1) as PSID).is_err());assert!(b.sid((b.words.as_ptr() as usize+8) as PSID).is_err());
    }
}
