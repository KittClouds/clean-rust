package holotheca_chronicle

import "core:sys/windows"

File :: windows.HANDLE
NO_FILE :: windows.INVALID_HANDLE_VALUE

Open_Mode :: enum { Read, Write_New, Append, Lock }

@(private)
wide :: proc(path: string, buf: []u16) -> cstring16 {
	if len(path) == 0 || len(path) + 1 >= len(buf) { return nil }
	return windows.utf8_to_wstring_buf(buf, path)
}

file_open :: proc(path: string, mode: Open_Mode) -> File {
	buf: [2048]u16 = ---
	w := wide(path, buf[:])
	if w == nil { return NO_FILE }
	access, share, how := windows.DWORD(windows.GENERIC_READ), windows.DWORD(windows.FILE_SHARE_READ), windows.DWORD(windows.OPEN_EXISTING)
	switch mode {
	case .Read: share |= windows.FILE_SHARE_WRITE
	case .Write_New: access |= windows.GENERIC_WRITE; how = windows.CREATE_ALWAYS
	case .Append: access |= windows.GENERIC_WRITE
	case .Lock: access |= windows.GENERIC_WRITE; share = 0; how = windows.OPEN_ALWAYS
	}
	return windows.CreateFileW(w, access, share, nil, how, windows.FILE_ATTRIBUTE_NORMAL, nil)
}

file_close :: proc(f: ^File) {
	if f^ != nil && f^ != NO_FILE { windows.CloseHandle(f^) }
	f^ = NO_FILE
}

file_write :: proc(f: File, bytes: []u8) -> bool {
	rest := bytes
	for len(rest) > 0 {
		n: windows.DWORD
		if !windows.WriteFile(f, raw_data(rest), windows.DWORD(min(len(rest), 1 << 26)), &n, nil) || n == 0 { return false }
		rest = rest[n:]
	}
	return true
}

file_read :: proc(f: File, into: []u8) -> bool {
	rest := into
	for len(rest) > 0 {
		n: windows.DWORD
		if !windows.ReadFile(f, raw_data(rest), windows.DWORD(min(len(rest), 1 << 26)), &n, nil) || n == 0 { return false }
		rest = rest[n:]
	}
	return true
}

file_seek :: proc(f: File, at: u64) -> bool { return bool(windows.SetFilePointerEx(f, windows.LARGE_INTEGER(at), nil, windows.FILE_BEGIN)) }
file_flush :: proc(f: File) -> bool { return bool(windows.FlushFileBuffers(f)) }
file_cut :: proc(f: File, size: u64) -> bool { return file_seek(f, size) && bool(windows.SetEndOfFile(f)) }

file_size :: proc(f: File) -> (u64, bool) {
	n: windows.LARGE_INTEGER
	ok := bool(windows.GetFileSizeEx(f, &n))
	return u64(n), ok && n >= 0
}

// The new name is in place, or the old file is untouched. Asks Windows to finish the rename on disk before returning.
file_publish :: proc(from, to: string) -> bool {
	a, b: [2048]u16 = ---, ---
	x, y := wide(from, a[:]), wide(to, b[:])
	return x != nil && y != nil && bool(windows.MoveFileExW(x, y, windows.MOVEFILE_REPLACE_EXISTING | windows.MOVEFILE_WRITE_THROUGH))
}

file_exists :: proc(path: string) -> bool {
	buf: [2048]u16 = ---
	w := wide(path, buf[:])
	return w != nil && windows.GetFileAttributesW(w) != windows.INVALID_FILE_ATTRIBUTES
}

file_remove :: proc(path: string) -> bool {
	buf: [2048]u16 = ---
	w := wide(path, buf[:])
	return w != nil && bool(windows.DeleteFileW(w))
}

folder_make :: proc(path: string) -> bool {
	buf: [2048]u16 = ---
	w := wide(path, buf[:])
	return w != nil && (bool(windows.CreateDirectoryW(w, nil)) || windows.GetLastError() == windows.ERROR_ALREADY_EXISTS)
}

// The whole file. Caller deletes.
file_load :: proc(path: string) -> (data: []u8, ok: bool) {
	f := file_open(path, .Read)
	if f == NO_FILE { return nil, false }
	defer file_close(&f)
	size := file_size(f) or_return
	err: Alloc_Error
	data, err = make([]u8, size)
	if err != nil { return nil, false }
	if !file_read(f, data) { delete(data); return nil, false }
	return data, true
}
