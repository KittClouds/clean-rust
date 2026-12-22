package seeker_models

// bionic-nli and bionic-audio each create their own Vulkan instance and device, and load the
// entry points into vendor:vulkan's process-wide procedure globals: whichever loaded last
// owns them. On this machine two devices resolve to different driver entry points
// (test_voice_and_nli_share_vulkan measured it), so the engines cannot simply coexist.
//
// Rule: every Vulkan engine here lives on ONE thread (the app's Vulkan worker), and every
// entry into an engine binds that engine's instance and device first. Binding is a no-op
// when it is already current.

import vk "vendor:vulkan"

@(private = "file")
g_bound_dev: vk.Device

// After a context is created its entry points are the loaded ones.
vk_bound :: proc(dev: vk.Device) {
	g_bound_dev = dev
}

vk_bind :: proc(inst: vk.Instance, dev: vk.Device) {
	if dev == nil || dev == g_bound_dev do return
	vk.load_proc_addresses_instance(inst)
	vk.load_proc_addresses_device(dev)
	g_bound_dev = dev
}

vk_unbound :: proc(dev: vk.Device) {
	if g_bound_dev == dev do g_bound_dev = nil
}

// True when two devices resolve the probe entry points identically (diagnostic only).
vk_devices_share_entry_points :: proc(a, b: vk.Device) -> bool {
	probes := [?]cstring{"vkQueueSubmit", "vkCmdDispatch", "vkCmdPushConstants", "vkAllocateMemory", "vkCreateBuffer"}
	for name in probes {
		if rawptr(vk.GetDeviceProcAddr(a, name)) != rawptr(vk.GetDeviceProcAddr(b, name)) do return false
	}
	return true
}
