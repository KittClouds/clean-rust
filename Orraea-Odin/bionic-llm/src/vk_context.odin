package bionic_llm

import "base:runtime"
import "core:dynlib"
import "core:fmt"
import "core:mem"
import "core:strings"
import vk "vendor:vulkan"

// Raw vendor:vulkan 1.3 compute context using Buffer Device Address (BDA),
// Synchronization2, f16/i8 storage, integer dot product (dp4a), dynamic subgroups,
// hardware timestamps, and a reusable 64 MiB host-visible staging ring.

Vk_Buffer :: struct {
	handle: vk.Buffer,
	memory: vk.DeviceMemory,
	size:   u64,
	addr:   u64,
	mapped: [^]u8,
}

Vk_Slab :: struct {
	buf:  Vk_Buffer,
	used: u64,
}

Vk_Context :: struct {
	lib:               dynlib.Library,
	instance:          vk.Instance,
	debug_messenger:   vk.DebugUtilsMessengerEXT,
	phys_device:       vk.PhysicalDevice,
	device:            vk.Device,
	queue:             vk.Queue,
	queue_family:      u32,
	cmd_pool:          vk.CommandPool,
	cmd_buf:           vk.CommandBuffer,
	copy_cmd_buf:      vk.CommandBuffer,
	fence:             vk.Fence,
	query_pool:        vk.QueryPool,
	query_cap:         u32,
	staging:           Vk_Buffer,
	mem_props:         vk.PhysicalDeviceMemoryProperties,
	caps:              Gpu_Caps,
	validation_errors: u32,
	validation_warns:  u32,
	first_val_msg:     [256]u8,
	first_val_len:     int,
}

@(private = "file")
g_val_errors: u32
@(private = "file")
g_val_warns: u32
@(private = "file")
g_first_val_msg: [256]u8
@(private = "file")
g_first_val_len: int

vk_validation_reset :: proc() {
	g_val_errors = 0
	g_val_warns = 0
	g_first_val_len = 0
}

vk_validation_errors :: proc() -> u32 {
	return g_val_errors
}

vk_validation_warnings :: proc() -> u32 {
	return g_val_warns
}

vk_validation_first_msg :: proc() -> string {
	return string(g_first_val_msg[:g_first_val_len])
}

@(private = "file")
vk_debug_callback :: proc "system" (
	severity: vk.DebugUtilsMessageSeverityFlagsEXT,
	types: vk.DebugUtilsMessageTypeFlagsEXT,
	data: ^vk.DebugUtilsMessengerCallbackDataEXT,
	userdata: rawptr,
) -> b32 {
	_ = types
	_ = userdata
	if .ERROR in severity {
		g_val_errors += 1
		if g_first_val_len == 0 && data != nil && data.pMessage != nil {
			msg := string(data.pMessage)
			n := min(len(msg), len(g_first_val_msg))
			copy(g_first_val_msg[:n], msg[:n])
			g_first_val_len = n
		}
		context = runtime.default_context()
		if data != nil && data.pMessage != nil {
			fmt.eprintln("[VK ERROR]", data.pMessage)
		}
	} else if .WARNING in severity {
		g_val_warns += 1
	}
	return false
}

@(private = "file")
find_mem_type :: proc(props: ^vk.PhysicalDeviceMemoryProperties, type_bits: u32, req: vk.MemoryPropertyFlags) -> (u32, bool) {
	for i: u32 = 0; i < props.memoryTypeCount; i += 1 {
		if (type_bits & (1 << i)) == 0 do continue
		if req <= props.memoryTypes[i].propertyFlags do return i, true
	}
	return 0, false
}

vk_has_instance_layer :: proc(name: string) -> bool {
	cnt: u32
	if vk.EnumerateInstanceLayerProperties(&cnt, nil) != .SUCCESS || cnt == 0 do return false
	layers := make([]vk.LayerProperties, cnt, context.temp_allocator)
	if vk.EnumerateInstanceLayerProperties(&cnt, raw_data(layers)) != .SUCCESS do return false
	for &l in layers {
		ln := strings.string_from_null_terminated_ptr(cast([^]u8)&l.layerName[0], len(l.layerName))
		if ln == name do return true
	}
	return false
}

vk_has_device_ext :: proc(pd: vk.PhysicalDevice, name: string) -> bool {
	cnt: u32
	if vk.EnumerateDeviceExtensionProperties(pd, nil, &cnt, nil) != .SUCCESS || cnt == 0 do return false
	exts := make([]vk.ExtensionProperties, cnt, context.temp_allocator)
	if vk.EnumerateDeviceExtensionProperties(pd, nil, &cnt, raw_data(exts)) != .SUCCESS do return false
	for &e in exts {
		en := strings.string_from_null_terminated_ptr(cast([^]u8)&e.extensionName[0], len(e.extensionName))
		if en == name do return true
	}
	return false
}

vk_context_init :: proc(enable_validation := false) -> (ctx: Vk_Context, err: Llm_Error) {
	lib, lib_ok := dynlib.load_library("vulkan-1.dll")
	if !lib_ok do return {}, .Vulkan_Load
	ctx.lib = lib
	defer if err != .None do vk_context_destroy(&ctx)

	get_proc, gp_ok := dynlib.symbol_address(lib, "vkGetInstanceProcAddr")
	if !gp_ok || get_proc == nil do return {}, .Vulkan_Load
	vk.load_proc_addresses_global(get_proc)

	app_info := vk.ApplicationInfo{
		sType              = .APPLICATION_INFO,
		pApplicationName   = "bionic-llm",
		applicationVersion = vk.MAKE_VERSION(0, 1, 0),
		pEngineName        = "orraea-bionic-llm",
		engineVersion      = vk.MAKE_VERSION(0, 1, 0),
		apiVersion         = vk.API_VERSION_1_3,
	}

	inst_exts := make([dynamic]cstring, 0, 4, context.temp_allocator)
	inst_layers := make([dynamic]cstring, 0, 2, context.temp_allocator)
	use_val := enable_validation && vk_has_instance_layer("VK_LAYER_KHRONOS_validation")
	if use_val {
		append(&inst_layers, cstring("VK_LAYER_KHRONOS_validation"))
		append(&inst_exts, cstring(vk.EXT_DEBUG_UTILS_EXTENSION_NAME))
	}

	inst_ci := vk.InstanceCreateInfo{
		sType                   = .INSTANCE_CREATE_INFO,
		pApplicationInfo        = &app_info,
		enabledLayerCount       = u32(len(inst_layers)),
		ppEnabledLayerNames     = len(inst_layers) > 0 ? raw_data(inst_layers) : nil,
		enabledExtensionCount   = u32(len(inst_exts)),
		ppEnabledExtensionNames = len(inst_exts) > 0 ? raw_data(inst_exts) : nil,
	}
	if vk.CreateInstance(&inst_ci, nil, &ctx.instance) != .SUCCESS {
		return {}, .Vulkan_Instance
	}
	vk.load_proc_addresses_instance(ctx.instance)

	if use_val {
		vk_validation_reset()
		ctx.caps.validation_enabled = true
		dm_ci := vk.DebugUtilsMessengerCreateInfoEXT{
			sType           = .DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
			messageSeverity = {.ERROR, .WARNING},
			messageType     = {.GENERAL, .VALIDATION, .PERFORMANCE},
			pfnUserCallback = vk_debug_callback,
			pUserData       = nil,
		}
		_ = vk.CreateDebugUtilsMessengerEXT(ctx.instance, &dm_ci, nil, &ctx.debug_messenger)
	}

	// Pick discrete GPU with highest local VRAM that supports Vulkan 1.3 + compute.
	pd_cnt: u32
	if vk.EnumeratePhysicalDevices(ctx.instance, &pd_cnt, nil) != .SUCCESS || pd_cnt == 0 {
		return {}, .Vulkan_Device
	}
	pds := make([]vk.PhysicalDevice, pd_cnt, context.temp_allocator)
	if vk.EnumeratePhysicalDevices(ctx.instance, &pd_cnt, raw_data(pds)) != .SUCCESS {
		return {}, .Vulkan_Device
	}
	best_pd: vk.PhysicalDevice
	best_score: u64 = 0
	for pd in pds {
		props: vk.PhysicalDeviceProperties
		vk.GetPhysicalDeviceProperties(pd, &props)
		if props.apiVersion < vk.API_VERSION_1_3 do continue
		mp: vk.PhysicalDeviceMemoryProperties
		vk.GetPhysicalDeviceMemoryProperties(pd, &mp)
		vram: u64 = 0
		for i: u32 = 0; i < mp.memoryHeapCount; i += 1 {
			if .DEVICE_LOCAL in mp.memoryHeaps[i].flags do vram += u64(mp.memoryHeaps[i].size)
		}
		score := vram + (props.deviceType == .DISCRETE_GPU ? u64(1) << 50 : 0)
		if score > best_score {
			best_score = score
			best_pd = pd
		}
	}
	if best_pd == nil do return {}, .Vulkan_Device
	ctx.phys_device = best_pd

	// Query Vulkan 1.1/1.2/1.3 + cooperative matrix properties & features.
	sg_props := vk.PhysicalDeviceSubgroupProperties{sType = .PHYSICAL_DEVICE_SUBGROUP_PROPERTIES}
	v13_props := vk.PhysicalDeviceVulkan13Properties{sType = .PHYSICAL_DEVICE_VULKAN_1_3_PROPERTIES, pNext = &sg_props}
	props2 := vk.PhysicalDeviceProperties2{sType = .PHYSICAL_DEVICE_PROPERTIES_2, pNext = &v13_props}
	vk.GetPhysicalDeviceProperties2(best_pd, &props2)
	vk.GetPhysicalDeviceMemoryProperties(best_pd, &ctx.mem_props)

	p := &props2.properties
	dev_name := strings.string_from_null_terminated_ptr(cast([^]u8)&p.deviceName[0], len(p.deviceName))
	ctx.caps.device_name_len = copy(ctx.caps.device_name[:], dev_name)
	ctx.caps.api_version = p.apiVersion
	ctx.caps.driver_version = p.driverVersion
	ctx.caps.vendor_id = p.vendorID
	ctx.caps.device_id = p.deviceID
	ctx.caps.max_storage_range = u64(p.limits.maxStorageBufferRange)
	ctx.caps.max_push_const_bytes = p.limits.maxPushConstantsSize
	ctx.caps.timestamp_period_ns = p.limits.timestampPeriod
	ctx.caps.subgroup_size = sg_props.subgroupSize
	ctx.caps.min_subgroup_size = v13_props.minSubgroupSize
	ctx.caps.max_subgroup_size = v13_props.maxSubgroupSize
	for i: u32 = 0; i < ctx.mem_props.memoryHeapCount; i += 1 {
		if .DEVICE_LOCAL in ctx.mem_props.memoryHeaps[i].flags {
			ctx.caps.vram_bytes += u64(ctx.mem_props.memoryHeaps[i].size)
		}
	}

	coop_ext := vk_has_device_ext(best_pd, vk.KHR_COOPERATIVE_MATRIX_EXTENSION_NAME)
	f_coop := vk.PhysicalDeviceCooperativeMatrixFeaturesKHR{sType = .PHYSICAL_DEVICE_COOPERATIVE_MATRIX_FEATURES_KHR}
	f13 := vk.PhysicalDeviceVulkan13Features{sType = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES, pNext = coop_ext ? &f_coop : nil}
	f12 := vk.PhysicalDeviceVulkan12Features{sType = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, pNext = &f13}
	f11 := vk.PhysicalDeviceVulkan11Features{sType = .PHYSICAL_DEVICE_VULKAN_1_1_FEATURES, pNext = &f12}
	feats2 := vk.PhysicalDeviceFeatures2{sType = .PHYSICAL_DEVICE_FEATURES_2, pNext = &f11}
	vk.GetPhysicalDeviceFeatures2(best_pd, &feats2)

	ctx.caps.bda = bool(f12.bufferDeviceAddress)
	ctx.caps.float16 = bool(f12.shaderFloat16)
	ctx.caps.int8 = bool(f12.shaderInt8)
	ctx.caps.storage_8bit = bool(f12.storageBuffer8BitAccess)
	ctx.caps.storage_16bit = bool(f11.storageBuffer16BitAccess)
	ctx.caps.scalar_block_layout = bool(f12.scalarBlockLayout)
	ctx.caps.sync2 = bool(f13.synchronization2)
	ctx.caps.dp4a = bool(f13.shaderIntegerDotProduct)
	ctx.caps.coop_matrix = coop_ext && bool(f_coop.cooperativeMatrix)

	if !ctx.caps.bda || !ctx.caps.float16 || !ctx.caps.int8 || !ctx.caps.storage_8bit ||
	   !ctx.caps.storage_16bit || !ctx.caps.scalar_block_layout || !ctx.caps.sync2 || !ctx.caps.dp4a {
		return {}, .Vulkan_Missing_Feature
	}

	// Pick dedicated compute queue if available, else graphics+compute.
	qf_cnt: u32
	vk.GetPhysicalDeviceQueueFamilyProperties(best_pd, &qf_cnt, nil)
	qfs := make([]vk.QueueFamilyProperties, qf_cnt, context.temp_allocator)
	vk.GetPhysicalDeviceQueueFamilyProperties(best_pd, &qf_cnt, raw_data(qfs))
	chosen_qf := ~u32(0)
	for qf, qi in qfs {
		if .COMPUTE in qf.queueFlags {
			if !(.GRAPHICS in qf.queueFlags) {
				chosen_qf = u32(qi)
				break
			}
			if chosen_qf == ~u32(0) do chosen_qf = u32(qi)
		}
	}
	if chosen_qf == ~u32(0) do return {}, .Vulkan_Device
	ctx.queue_family = chosen_qf

	// Enable strictly the required compute features.
	en_11 := vk.PhysicalDeviceVulkan11Features{
		sType                    = .PHYSICAL_DEVICE_VULKAN_1_1_FEATURES,
		storageBuffer16BitAccess = true,
	}
	en_12 := vk.PhysicalDeviceVulkan12Features{
		sType                   = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
		pNext                   = &en_11,
		storageBuffer8BitAccess = true,
		shaderFloat16           = true,
		shaderInt8              = true,
		scalarBlockLayout       = true,
		bufferDeviceAddress     = true,
	}
	en_13 := vk.PhysicalDeviceVulkan13Features{
		sType                   = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
		pNext                   = &en_12,
		synchronization2        = true,
		shaderIntegerDotProduct = true,
		subgroupSizeControl     = f13.subgroupSizeControl,
	}
	en_core := vk.PhysicalDeviceFeatures{
		shaderInt64 = feats2.features.shaderInt64,
		shaderInt16 = feats2.features.shaderInt16,
	}
	if !en_core.shaderInt64 || !en_core.shaderInt16 do return {}, .Vulkan_Missing_Feature

	dev_exts := make([dynamic]cstring, 0, 2, context.temp_allocator)
	if ctx.caps.coop_matrix {
		en_coop := vk.PhysicalDeviceCooperativeMatrixFeaturesKHR{
			sType             = .PHYSICAL_DEVICE_COOPERATIVE_MATRIX_FEATURES_KHR,
			pNext             = &en_13,
			cooperativeMatrix = true,
		}
		append(&dev_exts, cstring(vk.KHR_COOPERATIVE_MATRIX_EXTENSION_NAME))
		prio: f32 = 1.0
		q_ci := vk.DeviceQueueCreateInfo{
			sType            = .DEVICE_QUEUE_CREATE_INFO,
			queueFamilyIndex = ctx.queue_family,
			queueCount       = 1,
			pQueuePriorities = &prio,
		}
		dev_ci := vk.DeviceCreateInfo{
			sType                   = .DEVICE_CREATE_INFO,
			pNext                   = &en_coop,
			queueCreateInfoCount    = 1,
			pQueueCreateInfos       = &q_ci,
			enabledExtensionCount   = u32(len(dev_exts)),
			ppEnabledExtensionNames = raw_data(dev_exts),
			pEnabledFeatures        = &en_core,
		}
		if vk.CreateDevice(best_pd, &dev_ci, nil, &ctx.device) != .SUCCESS {
			return {}, .Vulkan_Device
		}
	} else {
		prio: f32 = 1.0
		q_ci := vk.DeviceQueueCreateInfo{
			sType            = .DEVICE_QUEUE_CREATE_INFO,
			queueFamilyIndex = ctx.queue_family,
			queueCount       = 1,
			pQueuePriorities = &prio,
		}
		dev_ci := vk.DeviceCreateInfo{
			sType                = .DEVICE_CREATE_INFO,
			pNext                = &en_13,
			queueCreateInfoCount = 1,
			pQueueCreateInfos    = &q_ci,
			pEnabledFeatures     = &en_core,
		}
		if vk.CreateDevice(best_pd, &dev_ci, nil, &ctx.device) != .SUCCESS {
			return {}, .Vulkan_Device
		}
	}
	vk.load_proc_addresses_device(ctx.device)
	vk.GetDeviceQueue(ctx.device, ctx.queue_family, 0, &ctx.queue)

	cp_ci := vk.CommandPoolCreateInfo{
		sType            = .COMMAND_POOL_CREATE_INFO,
		flags            = {.RESET_COMMAND_BUFFER},
		queueFamilyIndex = ctx.queue_family,
	}
	if vk.CreateCommandPool(ctx.device, &cp_ci, nil, &ctx.cmd_pool) != .SUCCESS {
		return {}, .Vulkan_Alloc
	}
	cb_ai := vk.CommandBufferAllocateInfo{
		sType              = .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool        = ctx.cmd_pool,
		level              = .PRIMARY,
		commandBufferCount = 2,
	}
	cbs: [2]vk.CommandBuffer
	if vk.AllocateCommandBuffers(ctx.device, &cb_ai, &cbs[0]) != .SUCCESS {
		return {}, .Vulkan_Alloc
	}
	ctx.cmd_buf = cbs[0]
	ctx.copy_cmd_buf = cbs[1]

	f_ci := vk.FenceCreateInfo{sType = .FENCE_CREATE_INFO}
	if vk.CreateFence(ctx.device, &f_ci, nil, &ctx.fence) != .SUCCESS {
		return {}, .Vulkan_Alloc
	}

	// Hardware timestamp query pool (up to 512 timestamps = 256 spans; covers 42-layer decode profile).
	ctx.query_cap = 512
	qp_ci := vk.QueryPoolCreateInfo{
		sType      = .QUERY_POOL_CREATE_INFO,
		queryType  = .TIMESTAMP,
		queryCount = ctx.query_cap,
	}
	if vk.CreateQueryPool(ctx.device, &qp_ci, nil, &ctx.query_pool) != .SUCCESS {
		ctx.query_pool = 0
		ctx.query_cap = 0
	}

	// Reusable 64 MiB host-visible staging ring for zero-mmap streaming GGUF uploads.
	sb, s_err := vk_buffer_create(&ctx, STAGING_RING_BYTES, {.TRANSFER_SRC, .TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT}, false)
	if s_err != .None do return {}, s_err
	mapped: rawptr
	if vk.MapMemory(ctx.device, sb.memory, 0, vk.DeviceSize(STAGING_RING_BYTES), {}, &mapped) != .SUCCESS {
		vk_buffer_destroy(&ctx, &sb)
		return {}, .Vulkan_Alloc
	}
	sb.mapped = cast([^]u8)mapped
	ctx.staging = sb
	return ctx, .None
}

vk_context_destroy :: proc(ctx: ^Vk_Context) {
	if ctx.device != nil {
		_ = vk.DeviceWaitIdle(ctx.device)
		vk_buffer_destroy(ctx, &ctx.staging)
		if ctx.query_pool != 0 do vk.DestroyQueryPool(ctx.device, ctx.query_pool, nil)
		if ctx.fence != 0 do vk.DestroyFence(ctx.device, ctx.fence, nil)
		if ctx.cmd_pool != 0 do vk.DestroyCommandPool(ctx.device, ctx.cmd_pool, nil)
		vk.DestroyDevice(ctx.device, nil)
	}
	if ctx.instance != nil {
		if ctx.debug_messenger != 0 {
			vk.DestroyDebugUtilsMessengerEXT(ctx.instance, ctx.debug_messenger, nil)
		}
		vk.DestroyInstance(ctx.instance, nil)
	}
	if ctx.lib != nil {
		_ = dynlib.unload_library(ctx.lib)
	}
	ctx^ = {}
}

vk_buffer_create :: proc(
	ctx: ^Vk_Context,
	size: u64,
	usage: vk.BufferUsageFlags,
	mem_flags: vk.MemoryPropertyFlags,
	with_bda := true,
) -> (buf: Vk_Buffer, err: Llm_Error) {
	u := usage
	if with_bda do u |= {.SHADER_DEVICE_ADDRESS}
	ci := vk.BufferCreateInfo{
		sType       = .BUFFER_CREATE_INFO,
		size        = vk.DeviceSize(size),
		usage       = u,
		sharingMode = .EXCLUSIVE,
	}
	if vk.CreateBuffer(ctx.device, &ci, nil, &buf.handle) != .SUCCESS {
		return {}, .Vulkan_Alloc
	}
	req: vk.MemoryRequirements
	vk.GetBufferMemoryRequirements(ctx.device, buf.handle, &req)
	mt, ok := find_mem_type(&ctx.mem_props, req.memoryTypeBits, mem_flags)
	if !ok {
		vk.DestroyBuffer(ctx.device, buf.handle, nil)
		return {}, .Vulkan_Alloc
	}
	alloc_flags := vk.MemoryAllocateFlagsInfo{
		sType = .MEMORY_ALLOCATE_FLAGS_INFO,
		flags = {.DEVICE_ADDRESS} if with_bda else {},
	}
	ai := vk.MemoryAllocateInfo{
		sType           = .MEMORY_ALLOCATE_INFO,
		pNext           = with_bda ? &alloc_flags : nil,
		allocationSize  = req.size,
		memoryTypeIndex = mt,
	}
	if vk.AllocateMemory(ctx.device, &ai, nil, &buf.memory) != .SUCCESS {
		vk.DestroyBuffer(ctx.device, buf.handle, nil)
		return {}, .Vulkan_Alloc
	}
	if vk.BindBufferMemory(ctx.device, buf.handle, buf.memory, 0) != .SUCCESS {
		vk.FreeMemory(ctx.device, buf.memory, nil)
		vk.DestroyBuffer(ctx.device, buf.handle, nil)
		return {}, .Vulkan_Alloc
	}
	buf.size = size
	if with_bda {
		bda_i := vk.BufferDeviceAddressInfo{
			sType  = .BUFFER_DEVICE_ADDRESS_INFO,
			buffer = buf.handle,
		}
		buf.addr = u64(vk.GetBufferDeviceAddress(ctx.device, &bda_i))
	}
	return buf, .None
}

vk_buffer_destroy :: proc(ctx: ^Vk_Context, buf: ^Vk_Buffer) {
	if ctx.device == nil || buf == nil do return
	if buf.mapped != nil && buf.memory != 0 {
		vk.UnmapMemory(ctx.device, buf.memory)
	}
	if buf.handle != 0 do vk.DestroyBuffer(ctx.device, buf.handle, nil)
	if buf.memory != 0 do vk.FreeMemory(ctx.device, buf.memory, nil)
	buf^ = {}
}

vk_barrier_compute :: #force_inline proc(cmd: vk.CommandBuffer) {
	mb := vk.MemoryBarrier2{
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER},
		srcAccessMask = {.SHADER_WRITE},
		dstStageMask  = {.COMPUTE_SHADER},
		dstAccessMask = {.SHADER_READ, .SHADER_WRITE},
	}
	dep := vk.DependencyInfo{
		sType              = .DEPENDENCY_INFO,
		memoryBarrierCount = 1,
		pMemoryBarriers    = &mb,
	}
	vk.CmdPipelineBarrier2(cmd, &dep)
}

vk_submit_and_wait :: proc(ctx: ^Vk_Context, cmd: vk.CommandBuffer) -> Llm_Error {
	_ = vk.ResetFences(ctx.device, 1, &ctx.fence)
	c := cmd
	si := vk.SubmitInfo{
		sType              = .SUBMIT_INFO,
		commandBufferCount = 1,
		pCommandBuffers    = &c,
	}
	if vk.QueueSubmit(ctx.queue, 1, &si, ctx.fence) != .SUCCESS do return .Vulkan_Submit
	if vk.WaitForFences(ctx.device, 1, &ctx.fence, true, max(u64)) != .SUCCESS do return .Vulkan_Submit
	return .None
}

vk_copy_to_device :: proc(ctx: ^Vk_Context, dst: vk.Buffer, dst_off: u64, src: []u8) -> Llm_Error {
	pos := u64(0)
	total := u64(len(src))
	for pos < total {
		chunk := min(total - pos, STAGING_RING_BYTES)
		mem.copy(ctx.staging.mapped, &src[pos], int(chunk))
		_ = vk.ResetCommandBuffer(ctx.copy_cmd_buf, {})
		bi := vk.CommandBufferBeginInfo{
			sType = .COMMAND_BUFFER_BEGIN_INFO,
			flags = {.ONE_TIME_SUBMIT},
		}
		if vk.BeginCommandBuffer(ctx.copy_cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
		reg := vk.BufferCopy{
			srcOffset = 0,
			dstOffset = vk.DeviceSize(dst_off + pos),
			size      = vk.DeviceSize(chunk),
		}
		vk.CmdCopyBuffer(ctx.copy_cmd_buf, ctx.staging.handle, dst, 1, &reg)
		if vk.EndCommandBuffer(ctx.copy_cmd_buf) != .SUCCESS do return .Vulkan_Submit
		if err := vk_submit_and_wait(ctx, ctx.copy_cmd_buf); err != .None do return err
		pos += chunk
	}
	return .None
}

vk_copy_from_device :: proc(ctx: ^Vk_Context, src: vk.Buffer, src_off: u64, dst: []u8) -> Llm_Error {
	pos := u64(0)
	total := u64(len(dst))
	for pos < total {
		chunk := min(total - pos, STAGING_RING_BYTES)
		_ = vk.ResetCommandBuffer(ctx.copy_cmd_buf, {})
		bi := vk.CommandBufferBeginInfo{
			sType = .COMMAND_BUFFER_BEGIN_INFO,
			flags = {.ONE_TIME_SUBMIT},
		}
		if vk.BeginCommandBuffer(ctx.copy_cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
		reg := vk.BufferCopy{
			srcOffset = vk.DeviceSize(src_off + pos),
			dstOffset = 0,
			size      = vk.DeviceSize(chunk),
		}
		vk.CmdCopyBuffer(ctx.copy_cmd_buf, src, ctx.staging.handle, 1, &reg)
		if vk.EndCommandBuffer(ctx.copy_cmd_buf) != .SUCCESS do return .Vulkan_Submit
		if err := vk_submit_and_wait(ctx, ctx.copy_cmd_buf); err != .None do return err
		mem.copy(&dst[pos], ctx.staging.mapped, int(chunk))
		pos += chunk
	}
	return .None
}

vk_caps_device_name :: proc(caps: ^Gpu_Caps) -> string {
	return string(caps.device_name[:caps.device_name_len])
}
