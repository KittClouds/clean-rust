package seeker_core

// Which keys still reach the shell while a panel's text field has the keyboard. The field
// takes its own editing keys first; of the rest only these pass. Everything else would
// change the note behind the panel: Ctrl+0 to 6 restyle its line, Ctrl+X and Ctrl+Z edit it.

@(private = "file") VK_F2 :: 0x71
@(private = "file") VK_BACKSLASH :: 0xDC // Ctrl+\ toggles the workspace sidebar

field_passes_key :: proc "contextless" (ctrl, alt: bool, vk: u32) -> bool {
	if vk == VK_F2 do return true
	if !ctrl || alt do return false
	switch vk {
	case 'S', 'N', 'O', 'J', 'H', VK_BACKSLASH:
		return true
	}
	return false
}
