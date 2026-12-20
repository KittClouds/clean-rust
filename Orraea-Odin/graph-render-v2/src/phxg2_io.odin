package graph_render_v2

import "core:mem"
import "core:sys/windows"
import sub "../../pharos-substrate/src"

Read_Session :: struct {
	event: windows.HANDLE,
}

Graph_Archive :: struct {
	handle:     windows.HANDLE,
	read_session: Read_Session,
	header:     Archive_Header,
	bricks:     []Brick_Meta,
	bvh:        Spatial_BVH,
	file_size:  u64,
	// Optional read-only view of the node section (archive_map_nodes).
	node_map:     windows.HANDLE,
	node_view:    rawptr,
	mapped_nodes: []Node_Hot,
}

// Maps the node section read-only so pickers can test nodes in place.
// Optional: callers fall back to archive_read_brick_nodes when it fails.
archive_map_nodes :: proc(archive: ^Graph_Archive) -> bool {
	if archive == nil || archive.handle == nil || archive.handle == windows.INVALID_HANDLE_VALUE do return false
	if len(archive.mapped_nodes) > 0 do return true
	nodes_bytes := archive.header.node_count * NODE_HOT_BYTES
	section_end := archive.header.nodes_offset + nodes_bytes
	if nodes_bytes == 0 || section_end > archive.file_size do return false
	granularity := u64(64 * 1024)
	view_offset := archive.header.nodes_offset - archive.header.nodes_offset % granularity
	view_bytes := section_end - view_offset
	mapping := windows.CreateFileMappingW(archive.handle, nil, windows.PAGE_READONLY, 0, 0, nil)
	if mapping == nil || mapping == windows.INVALID_HANDLE_VALUE do return false
	view := windows.MapViewOfFile(mapping, windows.FILE_MAP_READ, windows.DWORD(view_offset >> 32), windows.DWORD(view_offset & 0xFFFF_FFFF), windows.SIZE_T(view_bytes))
	if view == nil {
		windows.CloseHandle(mapping)
		return false
	}
	archive.node_map = mapping
	archive.node_view = view
	first := ([^]u8)(view)[archive.header.nodes_offset - view_offset:]
	archive.mapped_nodes = ([^]Node_Hot)(first)[:int(archive.header.node_count)]
	return true
}

archive_unmap_nodes :: proc(archive: ^Graph_Archive) {
	if archive == nil do return
	if archive.node_view != nil do windows.UnmapViewOfFile(archive.node_view)
	if archive.node_map != nil && archive.node_map != windows.INVALID_HANDLE_VALUE do windows.CloseHandle(archive.node_map)
	archive.node_view = nil
	archive.node_map = nil
	archive.mapped_nodes = nil
}

archive_read_session_open :: proc() -> (s: Read_Session, err: Archive_Error) {
	event := windows.CreateEventW(nil, windows.TRUE, windows.FALSE, nil)
	if event == nil || event == windows.INVALID_HANDLE_VALUE do return {}, .Io_Open
	return Read_Session{event = event}, .None
}

archive_read_session_close :: proc(s: ^Read_Session) {
	if s.event != nil && s.event != windows.INVALID_HANDLE_VALUE {
		windows.CloseHandle(s.event)
	}
	s.event = nil
}

archive_read_at :: proc(h: windows.HANDLE, session: ^Read_Session, offset: u64, dst: []u8) -> Archive_Error {
	if h == nil || h == windows.INVALID_HANDLE_VALUE || session == nil || session.event == nil do return .Io_Read
	if len(dst) == 0 do return .None

	total := 0
	for total < len(dst) {
		count := windows.DWORD(min(len(dst) - total, 0x4000_0000))
		ov: windows.OVERLAPPED
		ov.OffsetFull = offset + u64(total)
		ov.hEvent = session.event
		windows.ResetEvent(session.event)
		read: windows.DWORD
		ok := windows.ReadFile(h, raw_data(dst[total:]), count, &read, &ov)
		if !ok {
			if windows.GetLastError() != windows.ERROR_IO_PENDING do return .Io_Read
			if !windows.GetOverlappedResult(h, &ov, &read, windows.TRUE) do return .Io_Read
		}
		if read == 0 do return .Io_Read
		total += int(read)
	}
	return .None
}

archive_close :: proc(archive: ^Graph_Archive) {
	if archive == nil do return
	archive_unmap_nodes(archive)
	spatial_bvh_destroy(&archive.bvh)
	if archive.handle != nil && archive.handle != windows.INVALID_HANDLE_VALUE {
		windows.CloseHandle(archive.handle)
	}
	archive_read_session_close(&archive.read_session)
	if len(archive.bricks) > 0 do delete(archive.bricks)
	archive^ = {}
}

archive_open :: proc(path: string) -> (archive: Graph_Archive, err: Archive_Error) {
	wide: [4096]u16
	wpath := windows.utf8_to_wstring_buf(wide[:], path)
	if wpath == nil do return {}, .Io_Open

	h := windows.CreateFileW(
		wpath,
		windows.GENERIC_READ,
		windows.FILE_SHARE_READ,
		nil,
		windows.OPEN_EXISTING,
		windows.FILE_FLAG_OVERLAPPED | windows.FILE_FLAG_RANDOM_ACCESS,
		nil,
	)
	if h == nil || h == windows.INVALID_HANDLE_VALUE do return {}, .Io_Open

	size: windows.LARGE_INTEGER
	if !windows.GetFileSizeEx(h, &size) || size < 0 {
		windows.CloseHandle(h)
		return {}, .Io_Read
	}
	file_size := u64(size)
	if file_size < ARCHIVE_HEADER_BYTES {
		windows.CloseHandle(h)
		return {}, .Bad_Header
	}

	read_event, event_err := archive_read_session_open()
	if event_err != .None {
		windows.CloseHandle(h)
		return {}, event_err
	}
	defer if err != .None {
		spatial_bvh_destroy(&archive.bvh)
		if len(archive.bricks) > 0 do delete(archive.bricks)
		windows.CloseHandle(h)
		archive_read_session_close(&read_event)
	}

	header_bytes: [ARCHIVE_HEADER_BYTES]u8
	if archive_read_at(h, &read_event, 0, header_bytes[:]) != .None {
		err = .Io_Read
		return {}, err
	}
	header: Archive_Header
	mem.copy(&header, &header_bytes[0], ARCHIVE_HEADER_BYTES)
	layout, layout_err := phxg2_layout(header, file_size)
	if layout_err != .None {
		err = layout_err
		return {}, err
	}

	archive.handle = h
	archive.read_session = read_event
	archive.header = header
	archive.file_size = file_size
	archive.bricks = make([]Brick_Meta, int(header.brick_count), context.allocator)
	if len(archive.bricks) != int(header.brick_count) {
		err = .Bad_Header
		return {}, err
	}
	brick_bytes := (([^]u8)(raw_data(archive.bricks)))[:int(layout.bricks_bytes)]
	if u64(len(brick_bytes)) != layout.bricks_bytes {
		err = .Bad_Header
		return {}, err
	}
	if archive_read_at(h, &read_event, header.bricks_offset, brick_bytes) != .None {
		err = .Io_Read
		return {}, err
	}
	digest_input := make([]u8, ARCHIVE_HEADER_BYTES+int(layout.bricks_bytes), context.allocator)
	defer delete(digest_input)
	digest_header := header
	digest_header.source_blake3 = {}
	mem.copy(&digest_input[0], &digest_header, ARCHIVE_HEADER_BYTES)
	copy(digest_input[ARCHIVE_HEADER_BYTES:], brick_bytes)
	if sub.blake3_hash(digest_input) != header.source_blake3 {
		err = .Bad_Digest
		return {}, err
	}
	for brick in archive.bricks {
		if !validate_brick(brick, header) {
			err = .Bad_Brick
			return {}, err
		}
	}
	bvh, bvh_ok := spatial_bvh_build(archive.bricks, header.world_min, header.world_max)
	if !bvh_ok {
		err = .Bad_Brick
		return {}, err
	}
	archive.bvh = bvh
	err = .None
	return archive, err
}

archive_read_brick_nodes :: proc(archive: ^Graph_Archive, brick_index: u32, dst: []Node_Hot) -> (count: int, err: Archive_Error) {
	if archive == nil || brick_index >= u32(len(archive.bricks)) do return 0, .Out_Of_Range
	brick := archive.bricks[brick_index]
	count = int(brick.node_count)
	if len(dst) < count do return 0, .Short_Buffer
	offset := archive.header.nodes_offset + u64(brick.node_offset) * NODE_HOT_BYTES
	bytes := (([^]u8)(raw_data(dst)))[:count * NODE_HOT_BYTES]
	if archive_read_at(archive.handle, &archive.read_session, offset, bytes) != .None {
		return 0, .Io_Read
	}
	return count, .None
}

archive_read_brick_edges :: proc(archive: ^Graph_Archive, brick_index: u32, dst: []Edge_Hot) -> (count: int, err: Archive_Error) {
	if archive == nil || brick_index >= u32(len(archive.bricks)) do return 0, .Out_Of_Range
	brick := archive.bricks[brick_index]
	count = int(brick.edge_count)
	if len(dst) < count do return 0, .Short_Buffer
	if count == 0 do return 0, .None
	offset := archive.header.intra_edges_offset + u64(brick.edge_offset) * EDGE_HOT_BYTES
	bytes := (([^]u8)(raw_data(dst)))[:count * EDGE_HOT_BYTES]
	if archive_read_at(archive.handle, &archive.read_session, offset, bytes) != .None {
		return 0, .Io_Read
	}
	return count, .None
}

archive_read_cross_edges :: proc(archive: ^Graph_Archive, dst: []Cross_Edge_Hot) -> (count: int, err: Archive_Error) {
	if archive == nil || archive.header.cross_edge_count > u64(len(dst)) do return 0, .Short_Buffer
	count = int(archive.header.cross_edge_count)
	if count == 0 do return 0, .None
	offset := archive.header.cross_edges_offset
	bytes := (([^]u8)(raw_data(dst)))[:count * CROSS_EDGE_HOT_BYTES]
	if archive_read_at(archive.handle, &archive.read_session, offset, bytes) != .None {
		return 0, .Io_Read
	}
	return count, .None
}

archive_read_cross_edge :: proc(archive: ^Graph_Archive, edge_index: u64, dst: ^Cross_Edge_Hot) -> Archive_Error {
	if archive == nil || dst == nil || edge_index >= archive.header.cross_edge_count do return .Out_Of_Range
	bytes := (([^]u8)(dst))[:CROSS_EDGE_HOT_BYTES]
	return archive_read_at(
		archive.handle,
		&archive.read_session,
		archive.header.cross_edges_offset + edge_index*CROSS_EDGE_HOT_BYTES,
		bytes,
	)
}
