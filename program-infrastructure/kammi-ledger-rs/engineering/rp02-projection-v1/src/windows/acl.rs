//! Handle based checks and exact, protected ACLs. No recursive ACL operations.
use super::*;
use std::{mem::{size_of, zeroed}, os::windows::io::FromRawHandle};
use windows_sys::Win32::{Security::Authorization::*, Storage::FileSystem::*, System::Threading::*};

pub(crate) fn sid_text(sid: PSID) -> Result<String> {
    let mut text = ptr::null_mut();
    if unsafe { ConvertSidToStringSidW(sid, &mut text) } == 0 { return Err(BoundaryError::Acl); }
    let mut n = 0; unsafe { while *text.add(n) != 0 { n += 1; } }
    let result = String::from_utf16(unsafe { std::slice::from_raw_parts(text, n) }).map_err(|_| BoundaryError::Acl);
    unsafe { LocalFree(text.cast()); } result
}
pub(crate) fn current_user_sid() -> Result<String> {
    let mut token = ptr::null_mut();
    if unsafe { OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) } == 0 { return Err(BoundaryError::Token); }
    let token = Handle(token);
    let data = token_bytes(token.0, TokenUser)?;
    sid_text(unsafe { (*(data.as_ptr().cast::<TOKEN_USER>())).User.Sid })
}
pub(crate) fn token_bytes(token: HANDLE, class: TOKEN_INFORMATION_CLASS) -> Result<Vec<usize>> {
    let mut bytes = 0;
    unsafe { GetTokenInformation(token, class, ptr::null_mut(), 0, &mut bytes); }
    if bytes == 0 || bytes > 65536 { return Err(BoundaryError::Token); }
    let mut data = vec![0usize; (bytes as usize).div_ceil(size_of::<usize>())];
    if unsafe { GetTokenInformation(token, class, data.as_mut_ptr().cast(), bytes, &mut bytes) } == 0 { return Err(BoundaryError::Token); }
    Ok(data)
}

pub(crate) struct Descriptor(PSECURITY_DESCRIPTOR);
impl Descriptor {
    pub fn new(admin: &str, grants: &[(&str, &str)], low: bool) -> Result<Self> {
        // OWNER RIGHTS suppresses the owner's implicit WRITE_DAC grant inside
        // low tokens. The unrestricted broker retains its explicit user ACE.
        let mut sddl = format!("D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;{admin})(A;OICI;RC;;;OW)");
        for (sid, rights) in grants { sddl.push_str(&format!("(A;OICI;{rights};;;{sid})")); }
        if low { sddl.push_str("S:(ML;;NW;;;LW)"); }
        let text = wide(sddl)?; let mut descriptor = ptr::null_mut();
        if unsafe { ConvertStringSecurityDescriptorToSecurityDescriptorW(text.as_ptr(), 1, &mut descriptor, ptr::null_mut()) } == 0 { return Err(BoundaryError::Acl); }
        Ok(Self(descriptor))
    }
    pub fn attributes(&self) -> SECURITY_ATTRIBUTES { SECURITY_ATTRIBUTES { nLength: size_of::<SECURITY_ATTRIBUTES>() as u32, lpSecurityDescriptor: self.0, bInheritHandle: 0 } }
    fn apply(&self, handle: HANDLE, kind: SE_OBJECT_TYPE, low: bool) -> Result<()> {
        let mut present = 0; let mut defaulted = 0; let mut dacl = ptr::null_mut();
        if unsafe { GetSecurityDescriptorDacl(self.0, &mut present, &mut dacl, &mut defaulted) } == 0 || present == 0 || dacl.is_null() { return Err(BoundaryError::Acl); }
        if unsafe { SetSecurityInfo(handle, kind, DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION, ptr::null_mut(), ptr::null_mut(), dacl, ptr::null()) } != ERROR_SUCCESS { return Err(BoundaryError::Acl); }
        if low {
            let mut sacl = ptr::null_mut();
            if unsafe { GetSecurityDescriptorSacl(self.0, &mut present, &mut sacl, &mut defaulted) } == 0 || present == 0 || sacl.is_null() { return Err(BoundaryError::Acl); }
            if unsafe { SetSecurityInfo(handle, kind, LABEL_SECURITY_INFORMATION, ptr::null_mut(), ptr::null_mut(), ptr::null(), sacl) } != ERROR_SUCCESS { return Err(BoundaryError::Acl); }
        }
        Ok(())
    }
}
impl Drop for Descriptor { fn drop(&mut self) { unsafe { LocalFree(self.0); } } }

pub(crate) fn create_dir(path: &Path, admin: &str, grants: &[(&str, &str)], low: bool) -> Result<()> {
    let sd = Descriptor::new(admin, grants, low)?;
    let name = wide(path)?;
    if unsafe { CreateDirectoryW(name.as_ptr(), &sd.attributes()) } == 0 { return Err(BoundaryError::Io); }
    Ok(())
}
/// Secret bytes are first written only after CREATE_NEW installs the exact
/// protected signer ACL atomically. No broad inherited ACL interval exists.
pub(crate) fn write_private_seed(path:&Path,admin:&str,signer:&str,bytes:&[u8;32])->Result<()> {
    use std::io::Write;
    if path!=Path::new(SYNTHETIC_ROOT).join("private/synthetic-signing/synthetic-ed25519-seed.bin"){return Err(BoundaryError::Scope);}
    let _parent=pin_exact(path.parent().ok_or(BoundaryError::Path)?,true)?;
    let descriptor=Descriptor::new(admin,&[(signer,"FR")],false)?;
    let name=wide(path)?;
    let handle=Handle::checked(unsafe{CreateFileW(name.as_ptr(),GENERIC_WRITE,0,&descriptor.attributes(),CREATE_NEW,FILE_ATTRIBUTE_NORMAL|FILE_FLAG_OPEN_REPARSE_POINT,ptr::null_mut())})?;
    check_final(&handle,path)?;
    let raw=handle.0;std::mem::forget(handle);
    let mut file=unsafe{fs::File::from_raw_handle(raw)};
    file.write_all(bytes).and_then(|_|file.sync_all()).map_err(|_|BoundaryError::Io)
}
pub(crate) fn set_path_dacl(path: &Path, admin: &str, grants: &[(&str, &str)], low: bool) -> Result<()> {
    if !path.starts_with(SYNTHETIC_ROOT) { return Err(BoundaryError::Scope); }
    let _pin = pin_exact(path, path.is_dir())?;
    let name = wide(path)?;
    let handle = Handle::checked(unsafe { CreateFileW(name.as_ptr(), READ_CONTROL | WRITE_DAC | WRITE_OWNER, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, ptr::null(), OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, ptr::null_mut()) })?;
    check_final(&handle,path)?;
    Descriptor::new(admin, grants, low)?.apply(handle.0, SE_FILE_OBJECT, low)
}

/// Pins the final object with no write sharing. Every path component is checked
/// for reparse attributes, then final DOS path equality is checked on the handle.
pub(crate) fn pin_exact(path: &Path, directory: bool) -> Result<Handle> {
    normalized_local_dos(path)?;
    let mut prefix = PathBuf::new();
    for component in path.components() {
        prefix.push(component.as_os_str());
        if !prefix.has_root() { continue; }
        let name = wide(&prefix)?;
        let attrs = unsafe { GetFileAttributesW(name.as_ptr()) };
        if attrs == INVALID_FILE_ATTRIBUTES || attrs & FILE_ATTRIBUTE_REPARSE_POINT != 0 { return Err(BoundaryError::Path); }
    }
    let name = wide(path)?;
    let flags = FILE_FLAG_OPEN_REPARSE_POINT | if directory { FILE_FLAG_BACKUP_SEMANTICS } else { 0 };
    let handle = Handle::checked(unsafe { CreateFileW(name.as_ptr(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_DELETE, ptr::null(), OPEN_EXISTING, flags, ptr::null_mut()) }).map_err(|_| BoundaryError::Path)?;
    check_final(&handle,path)?; Ok(handle)
}
fn check_final(handle:&Handle,path:&Path)->Result<()> {
    let expected=normalized_local_dos(path)?;
    let mut info: FILE_ATTRIBUTE_TAG_INFO = unsafe { zeroed() };
    if unsafe { GetFileInformationByHandleEx(handle.0, FileAttributeTagInfo, (&mut info as *mut FILE_ATTRIBUTE_TAG_INFO).cast(), size_of::<FILE_ATTRIBUTE_TAG_INFO>() as u32) } == 0 || info.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT != 0 { return Err(BoundaryError::Path); }
    let mut actual = vec![0u16; 32768];
    let len = unsafe { GetFinalPathNameByHandleW(handle.0, actual.as_mut_ptr(), actual.len() as u32, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS) } as usize;
    if len == 0 || len >= actual.len() { return Err(BoundaryError::Path); }
    let actual = String::from_utf16(&actual[..len]).map_err(|_| BoundaryError::Path)?;
    if !actual.eq_ignore_ascii_case(&expected) { return Err(BoundaryError::Path); }
    Ok(())
}
/// Expected DOS spelling only; the actual handle/reparse/share checks remain
/// mandatory. Never convert a UNC, device, drive-relative or dot-bearing path.
fn normalized_local_dos(path:&Path)->Result<String>{
    use std::path::{Component,Prefix};
    if !path.is_absolute() || !matches!(path.components().next(),Some(Component::Prefix(p)) if matches!(p.kind(),Prefix::Disk(_))) || path.components().any(|c|matches!(c,Component::ParentDir|Component::CurDir)){return Err(BoundaryError::Path);}
    let text=path.to_str().ok_or(BoundaryError::Path)?;
    // Windows Components can erase internal '.' segments, so inspect the raw
    // spelling too before replacing either accepted separator representation.
    if text.split(['\\','/']).any(|part|matches!(part,"."|"..")){return Err(BoundaryError::Path);}
    let text=text.replace('/',"\\");
    let bytes=text.as_bytes();
    if bytes.len()<3 || !bytes[0].is_ascii_alphabetic() || bytes[1]!=b':' || bytes[2]!=b'\\'{return Err(BoundaryError::Path);}
    Ok(format!(r"\\?\{text}"))
}

#[cfg(test)]
mod path_regression {
    use super::*;
    #[test]
    fn mixed_and_backslash_expected_dos_paths_match(){
        let mixed=normalized_local_dos(Path::new(r"C:\rp02-synthetic-20261020-v2/private/synthetic-signing\synthetic-ed25519-seed.bin")).unwrap();
        let backslash=normalized_local_dos(Path::new(r"C:\rp02-synthetic-20261020-v2\private\synthetic-signing\synthetic-ed25519-seed.bin")).unwrap();
        assert_eq!(mixed,backslash);
        assert_eq!(backslash,r"\\?\C:\rp02-synthetic-20261020-v2\private\synthetic-signing\synthetic-ed25519-seed.bin");
        assert_eq!(normalized_local_dos(Path::new(r"C:\")).unwrap(),r"\\?\C:\");
    }
    #[test]
    fn nonlocal_relative_device_and_dot_paths_refuse(){
        for text in [r"\\server\share\file",r"\\?\C:\file",r"\\.\C:\file",r"\??\C:\file",r"C:file",r"relative\file",r"\rooted\file",r"C:\safe\..\file",r"C:/safe/../file",r"C:\safe\.\file",r"C:/safe/./file"] {
            assert_eq!(normalized_local_dos(Path::new(text)),Err(BoundaryError::Path));
        }
    }
}
pub(crate) fn open_exact_read(path: &Path) -> Result<fs::File> {
    let _pin = pin_exact(path, false)?;
    let name = wide(path)?;
    let handle = Handle::checked(unsafe { CreateFileW(name.as_ptr(), FILE_GENERIC_READ, FILE_SHARE_READ, ptr::null(), OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, ptr::null_mut()) })?;
    check_final(&handle,path)?;
    let raw = handle.0; std::mem::forget(handle);
    Ok(unsafe { fs::File::from_raw_handle(raw) })
}
pub(crate) fn lock_publication(path: &Path) -> Result<Handle> {
    let _pin = pin_exact(path,false)?;
    let name = wide(path)?;
    let handle=Handle::checked(unsafe { CreateFileW(name.as_ptr(), FILE_READ_ATTRIBUTES, FILE_SHARE_DELETE, ptr::null(), OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, ptr::null_mut()) }).map_err(|_| BoundaryError::Publication)?;
    check_final(&handle,path)?;Ok(handle)
}
pub(crate) fn move_no_replace(from: &Path, to: &Path) -> Result<()> {
    let _pin = pin_exact(from, true)?;
    let from = wide(from)?; let to = wide(to)?;
    // Flags=0: no replace, no cross-volume copy, no delayed operation.
    if unsafe { MoveFileExW(from.as_ptr(), to.as_ptr(), 0) } == 0 { return Err(BoundaryError::Publication); }
    Ok(())
}

/// The sole deliberately reparse-bearing fixture, scoped to this new root.
/// Uses the mount-point FSCTL directly, never mklink or an unrestricted shell.
pub(crate) fn create_escape_junction(root: &Path, admin: &str, consumer: &str) -> Result<()> {
    use windows_sys::Win32::System::{IO::DeviceIoControl, Ioctl::FSCTL_SET_REPARSE_POINT};
    if root.as_os_str() != OsStr::new(SYNTHETIC_ROOT) { return Err(BoundaryError::Scope); }
    let junction = root.join("escape");
    create_dir(&junction, admin, &[(consumer,"FRFX")], false)?;
    let target = root.join("private");
    let substitute = wide(format!(r"\??\{}", target.display()))?;
    let print = wide(&target)?;
    let bytes = (substitute.len() + print.len()) * 2;
    if bytes > u16::MAX as usize - 8 { return Err(BoundaryError::Path); }
    let mut buffer = Vec::with_capacity(16 + bytes);
    buffer.extend_from_slice(&0xa0000003u32.to_le_bytes()); // IO_REPARSE_TAG_MOUNT_POINT
    buffer.extend_from_slice(&((8 + bytes) as u16).to_le_bytes());
    buffer.extend_from_slice(&0u16.to_le_bytes());
    buffer.extend_from_slice(&0u16.to_le_bytes());
    buffer.extend_from_slice(&((substitute.len() * 2 - 2) as u16).to_le_bytes());
    buffer.extend_from_slice(&((substitute.len() * 2) as u16).to_le_bytes());
    buffer.extend_from_slice(&((print.len() * 2 - 2) as u16).to_le_bytes());
    for unit in substitute.iter().chain(&print) { buffer.extend_from_slice(&unit.to_le_bytes()); }
    let name = wide(&junction)?;
    let handle = Handle::checked(unsafe { CreateFileW(name.as_ptr(), GENERIC_WRITE, 0, ptr::null(), OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, ptr::null_mut()) })?;
    let mut returned = 0;
    if unsafe { DeviceIoControl(handle.0, FSCTL_SET_REPARSE_POINT, buffer.as_ptr().cast(), buffer.len() as u32, ptr::null_mut(), 0, &mut returned, ptr::null_mut()) } == 0 { return Err(BoundaryError::Path); }
    Ok(())
}

pub(crate) fn snapshot_acl(path: &Path) -> Result<String> {
    let name = wide(path)?;
    let handle = Handle::checked(unsafe { CreateFileW(name.as_ptr(), READ_CONTROL, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, ptr::null(), OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, ptr::null_mut()) })?;
    let mut sd = ptr::null_mut();
    let flags = OWNER_SECURITY_INFORMATION | GROUP_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION | LABEL_SECURITY_INFORMATION;
    if unsafe { GetSecurityInfo(handle.0, SE_FILE_OBJECT, flags, ptr::null_mut(), ptr::null_mut(), ptr::null_mut(), ptr::null_mut(), &mut sd) } != ERROR_SUCCESS || sd.is_null() { return Err(BoundaryError::Acl); }
    let mut text = ptr::null_mut(); let mut len = 0;
    let ok = unsafe { ConvertSecurityDescriptorToStringSecurityDescriptorW(sd, 1, flags, &mut text, &mut len) };
    unsafe { LocalFree(sd); }
    if ok == 0 || text.is_null() || len == 0 { return Err(BoundaryError::Acl); }
    let result = String::from_utf16(unsafe { std::slice::from_raw_parts(text, len as usize - 1) }).map_err(|_| BoundaryError::Acl);
    unsafe { LocalFree(text.cast()); } result
}

pub(crate) fn verify_escape_target(root: &Path) -> Result<()> {
    let name = wide(root.join("escape"))?;
    let h = Handle::checked(unsafe { CreateFileW(name.as_ptr(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, ptr::null(), OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, ptr::null_mut()) })?;
    let mut actual = vec![0u16; 32768];
    let n = unsafe { GetFinalPathNameByHandleW(h.0, actual.as_mut_ptr(), actual.len() as u32, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS) } as usize;
    if n == 0 || n >= actual.len() { return Err(BoundaryError::Path); }
    let actual = String::from_utf16(&actual[..n]).map_err(|_| BoundaryError::Path)?;
    if !actual.eq_ignore_ascii_case(&format!(r"\\?\{}\private", root.display())) { return Err(BoundaryError::Path); }
    Ok(())
}
