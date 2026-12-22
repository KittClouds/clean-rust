package main

import win "core:sys/windows"

foreign import user32_extra "system:User32.lib"
foreign import kernel32_extra "system:Kernel32.lib"

@(default_calling_convention = "system")
foreign user32_extra {
	GetDoubleClickTime :: proc() -> u32 ---
}

@(default_calling_convention = "system")
foreign kernel32_extra {
	GetTickCount :: proc() -> u32 ---
}

wstr :: #force_inline proc "contextless" (p: [^]u16) -> win.LPCWSTR {
	return win.LPCWSTR(p)
}
