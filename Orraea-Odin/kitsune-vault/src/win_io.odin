package kitsune_vault

import "core:os"
import "core:sys/windows"

win_to_wide :: proc(buf: []u16, s: string) -> (windows.wstring, []u16, bool) {
	if len(s) == 0 do return nil, nil, false
	w := windows.utf8_to_wstring_buf(buf, s)
	if w != nil do return w, nil, true
	// Fallback heap alloc for long paths (> 1023 UTF-16 code units)
	heap_w := windows.utf8_to_wstring_alloc(s, context.allocator)
	if heap_w == nil do return nil, nil, false
	// Caller must not leak if heap_w was used; track via slice length = len(s)*2 + 1?
	// Even simpler: allocate explicit []u16 and pass to utf8_to_wstring_buf.
	alloc_buf := make([]u16, len(s) + 4, context.allocator)
	w2 := windows.utf8_to_wstring_buf(alloc_buf, s)
	if w2 == nil {
		delete(alloc_buf)
		return nil, nil, false
	}
	return w2, alloc_buf, true
}

win_ensure_dir :: proc(dir_path: string) -> Vault_Error {
	if len(dir_path) == 0 do return .Invalid_Argument
	if os.exists(dir_path) {
		if os.is_dir(dir_path) do return .None
		return .Io_Open_Failed
	}
	// Recursively create parent directories
	last_sep := -1
	for i := len(dir_path) - 1; i >= 0; i -= 1 {
		if dir_path[i] == '/' || dir_path[i] == '\\' {
			last_sep = i
			break
		}
	}
	if last_sep > 0 {
		parent := dir_path[:last_sep]
		// Avoid trying to create drive root like "C:"
		if !(len(parent) == 2 && parent[1] == ':') {
			err := win_ensure_dir(parent)
			if err != .None do return err
		}
	}
	err := os.make_directory(dir_path)
	if err != nil && !os.exists(dir_path) {
		return .Io_Open_Failed
	}
	return .None
}

win_read_session_init :: proc() -> (Read_Session, Vault_Error) {
	ev := windows.CreateEventW(nil, windows.TRUE, windows.FALSE, nil)
	if ev == nil || ev == windows.INVALID_HANDLE_VALUE {
		return {}, .Io_Open_Failed
	}
	return Read_Session{event = ev}, .None
}

win_read_session_destroy :: proc(s: ^Read_Session) {
	if s.event != nil && s.event != windows.INVALID_HANDLE_VALUE {
		windows.CloseHandle(s.event)
	}
	s.event = nil
}

win_close_handle :: proc(h: ^windows.HANDLE) {
	if h^ != nil && h^ != windows.INVALID_HANDLE_VALUE {
		windows.CloseHandle(h^)
	}
	h^ = nil
}

win_get_file_size :: proc(h: windows.HANDLE) -> (u64, Vault_Error) {
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return 0, .Io_Open_Failed
	sz: windows.LARGE_INTEGER
	if !windows.GetFileSizeEx(h, &sz) {
		return 0, .Io_Seek_Failed
	}
	if sz < 0 do return 0, .Io_Seek_Failed
	return u64(sz), .None
}

win_set_eof :: proc(h: windows.HANDLE, size: u64) -> Vault_Error {
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return .Io_Open_Failed
	li := windows.LARGE_INTEGER(i64(size))
	if !windows.SetFilePointerEx(h, li, nil, windows.FILE_BEGIN) {
		return .Io_Seek_Failed
	}
	if !windows.SetEndOfFile(h) {
		return .Io_Truncate_Failed
	}
	return .None
}

// Opens or creates a writable pack/bao file, truncates any uncommitted tail beyond hwm_offset,
// and pre-allocates to max(hwm_offset, prealloc_bytes) via SetFilePointerEx + SetEndOfFile.
// Returns (handle, current_alloc_bytes, truncated_orphan_bytes, err).
win_open_writable_prealloc :: proc(
	path: string,
	hwm_offset: u64,
	prealloc_bytes: u64,
) -> (windows.HANDLE, u64, u64, Vault_Error) {
	wbuf: [1024]u16
	wpath, heap_w, ok := win_to_wide(wbuf[:], path)
	if !ok do return nil, 0, 0, .Invalid_Argument
	defer if heap_w != nil do delete(heap_w)

	h := windows.CreateFileW(
		wpath,
		windows.GENERIC_READ | windows.GENERIC_WRITE,
		windows.FILE_SHARE_READ,
		nil,
		windows.OPEN_ALWAYS,
		windows.FILE_ATTRIBUTE_NORMAL | windows.FILE_FLAG_RANDOM_ACCESS,
		nil,
	)
	if h == nil || h == windows.INVALID_HANDLE_VALUE {
		return nil, 0, 0, .Io_Open_Failed
	}

	cur_size, sz_err := win_get_file_size(h)
	if sz_err != .None {
		windows.CloseHandle(h)
		return nil, 0, 0, sz_err
	}

	truncated_bytes := u64(0)
	if cur_size > hwm_offset {
		truncated_bytes = cur_size - hwm_offset
	}

	// Deterministic crash recovery: truncate to hwm_offset to wipe any torn orphan tail,
	// then extend to prealloc_bytes so the OS guarantees newly extended tail reads as 0x00.
	if cur_size != hwm_offset {
		if err := win_set_eof(h, hwm_offset); err != .None {
			windows.CloseHandle(h)
			return nil, 0, 0, err
		}
	}

	target_alloc := max(hwm_offset, prealloc_bytes)
	if target_alloc > hwm_offset {
		if err := win_set_eof(h, target_alloc); err != .None {
			windows.CloseHandle(h)
			return nil, 0, 0, err
		}
	}

	if cur_size != hwm_offset || target_alloc > hwm_offset {
		if !windows.FlushFileBuffers(h) {
			windows.CloseHandle(h)
			return nil, 0, 0, .Io_Flush_Failed
		}
	}

	return h, target_alloc, truncated_bytes, .None
}

// Opens an existing file for lock-free concurrent OVERLAPPED positional reads (ZERO mmap).
win_open_overlapped_reader :: proc(path: string, allow_concurrent_writer: bool) -> (windows.HANDLE, Vault_Error) {
	wbuf: [1024]u16
	wpath, heap_w, ok := win_to_wide(wbuf[:], path)
	if !ok do return nil, .Invalid_Argument
	defer if heap_w != nil do delete(heap_w)

	share := windows.FILE_SHARE_READ
	if allow_concurrent_writer {
		share |= windows.FILE_SHARE_WRITE
	}

	h := windows.CreateFileW(
		wpath,
		windows.GENERIC_READ,
		share,
		nil,
		windows.OPEN_EXISTING,
		windows.FILE_FLAG_OVERLAPPED | windows.FILE_FLAG_RANDOM_ACCESS,
		nil,
	)
	if h == nil || h == windows.INVALID_HANDLE_VALUE {
		return nil, .Io_Open_Failed
	}
	return h, .None
}

// Lock-free concurrent positional read using Windows OVERLAPPED (never touches file pointer, ZERO mmap).
win_read_positional :: proc(
	h: windows.HANDLE,
	session: ^Read_Session,
	offset: u64,
	dst: []u8,
) -> Vault_Error {
	if len(dst) == 0 do return .None
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return .Io_Open_Failed

	local_session := false
	sess := session
	tmp_sess: Read_Session
	if sess == nil || sess.event == nil {
		var_sess, s_err := win_read_session_init()
		if s_err != .None do return s_err
		tmp_sess = var_sess
		sess = &tmp_sess
		local_session = true
	}
	defer if local_session do win_read_session_destroy(&tmp_sess)

	total_read := 0
	for total_read < len(dst) {
		rem := len(dst) - total_read
		chunk_len := windows.DWORD(min(rem, 0x4000_0000)) // <= 1 GiB per ReadFile
		ov: windows.OVERLAPPED
		ov.OffsetFull = offset + u64(total_read)
		ov.hEvent = sess.event
		windows.ResetEvent(sess.event)

		bytes_read: windows.DWORD = 0
		ok := windows.ReadFile(h, raw_data(dst[total_read:]), chunk_len, &bytes_read, &ov)
		if !ok {
			last_err := windows.GetLastError()
			if last_err != windows.ERROR_IO_PENDING {
				return .Io_Read_Failed
			}
			if !windows.GetOverlappedResult(h, &ov, &bytes_read, windows.TRUE) {
				return .Io_Read_Failed
			}
		}
		if bytes_read == 0 {
			return .Io_Read_Failed
		}
		total_read += int(bytes_read)
	}
	return .None
}

// Synchronous positional read (for single-threaded startup scan on a non-OVERLAPPED handle).
win_read_sync_at :: proc(h: windows.HANDLE, offset: u64, dst: []u8) -> (int, Vault_Error) {
	if len(dst) == 0 do return 0, .None
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return 0, .Io_Open_Failed

	li := windows.LARGE_INTEGER(i64(offset))
	if !windows.SetFilePointerEx(h, li, nil, windows.FILE_BEGIN) {
		return 0, .Io_Seek_Failed
	}
	total_read := 0
	for total_read < len(dst) {
		rem := len(dst) - total_read
		chunk_len := windows.DWORD(min(rem, 0x4000_0000))
		bytes_read: windows.DWORD = 0
		if !windows.ReadFile(h, raw_data(dst[total_read:]), chunk_len, &bytes_read, nil) {
			return total_read, .Io_Read_Failed
		}
		if bytes_read == 0 do break
		total_read += int(bytes_read)
	}
	return total_read, .None
}

// Positional write at exact byte offset on active pack/bao handle.
win_write_at :: proc(h: windows.HANDLE, offset: u64, data: []u8) -> Vault_Error {
	if len(data) == 0 do return .None
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return .Io_Open_Failed

	li := windows.LARGE_INTEGER(i64(offset))
	if !windows.SetFilePointerEx(h, li, nil, windows.FILE_BEGIN) {
		return .Io_Seek_Failed
	}

	written_total := 0
	for written_total < len(data) {
		rem := len(data) - written_total
		chunk_len := windows.DWORD(min(rem, 0x4000_0000))
		written: windows.DWORD = 0
		if !windows.WriteFile(h, raw_data(data[written_total:]), chunk_len, &written, nil) {
			return .Io_Write_Failed
		}
		if written == 0 {
			return .Io_Write_Failed
		}
		written_total += int(written)
	}
	return .None
}

win_flush :: proc(h: windows.HANDLE) -> Vault_Error {
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return .Io_Open_Failed
	if !windows.FlushFileBuffers(h) do return .Io_Flush_Failed
	return .None
}

win_set_read_only :: proc(path: string, read_only: bool) -> Vault_Error {
	wbuf: [1024]u16
	wpath, heap_w, ok := win_to_wide(wbuf[:], path)
	if !ok do return .Invalid_Argument
	defer if heap_w != nil do delete(heap_w)

	attr := windows.GetFileAttributesW(wpath)
	if attr == 0xFFFF_FFFF {
		return .Io_Attr_Failed
	}
	if read_only {
		attr |= windows.FILE_ATTRIBUTE_READONLY
	} else {
		attr &= ~windows.FILE_ATTRIBUTE_READONLY
	}
	if !windows.SetFileAttributesW(wpath, attr) {
		return .Io_Attr_Failed
	}
	return .None
}

win_open_sync_ro :: proc(path: string) -> (windows.HANDLE, Vault_Error) {
	wbuf: [1024]u16
	wpath, heap_w, ok := win_to_wide(wbuf[:], path)
	if !ok do return nil, .Invalid_Argument
	defer if heap_w != nil do delete(heap_w)

	h := windows.CreateFileW(
		wpath,
		windows.GENERIC_READ,
		windows.FILE_SHARE_READ | windows.FILE_SHARE_WRITE,
		nil,
		windows.OPEN_EXISTING,
		windows.FILE_ATTRIBUTE_NORMAL | windows.FILE_FLAG_SEQUENTIAL_SCAN,
		nil,
	)
	if h == nil || h == windows.INVALID_HANDLE_VALUE {
		return nil, .Io_Open_Failed
	}
	return h, .None
}
