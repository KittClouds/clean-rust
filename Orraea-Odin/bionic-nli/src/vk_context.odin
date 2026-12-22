package bionic_nli

import "base:runtime"
import "core:dynlib"
import "core:fmt"
import "core:strings"
import vk "vendor:vulkan"

// Standalone raw vendor:vulkan 1.3 compute context for bionic-nli.
// Enables BDA, Synchronization2, f16/i8 storage, scalar_block_layout, dynamic subgroups,
// hardware timestamps, and VK_KHR_cooperative_matrix (coopmat1 16x16x16 FP16->FP32 when supported).
// coopmat2 is explicitly NOT requested or enabled.

Vk_Buffer :: struct {
	handle: vk.Buffer,
	memory: vk.DeviceMemory,
	size:   u64,
	addr:   u64,
	mapped: [^]u8,
}

Vk_Context :: struct {
	lib:             dynlib.Library,
	instance:        vk.Instance,
	debug_messenger: vk.DebugUtilsMessengerEXT,
	phys_device:     vk.PhysicalDevice,
	device:          vk.Device,
	queue:           vk.Queue,
	queue_family:    u32,
	cmd_pool:        vk.CommandPool,
	cmd_buf:         vk.CommandBuffer,
	copy_cmd_buf:    vk.CommandBuffer,
	fence:           vk.Fence,
	query_pool:      vk.QueryPool,
	query_cap:       u32,
	staging:         Vk_Buffer,
	mem_props:       vk.PhysicalDeviceMemoryProperties,
	caps:            Gpu_Caps,
}

@(private = "file") g_val_errors: u32
@(private = "file") g_val_warns: u32
@(private = "file") g_first_val_msg: [256]u8
@(private = "file") g_first_val_len: int

vk_validation_reset :: proc() { g_val_errors = 0; g_val_warns = 0; g_first_val_len = 0 }
vk_validation_errors :: proc() -> u32 { return g_val_errors }
vk_validation_warnings :: proc() -> u32 { return g_val_warns }
vk_validation_first_msg :: proc() -> string { return string(g_first_val_msg[:g_first_val_len]) }

@(private = "file")
vk_debug_callback :: proc "system" (
	severity: vk.DebugUtilsMessageSeverityFlagsEXT,
	types: vk.DebugUtilsMessageTypeFlagsEXT,
	data: ^vk.DebugUtilsMessengerCallbackDataEXT,
	userdata: rawptr,
) -> b32 {
	_ = types; _ = userdata
	if .ERROR in severity {
		g_val_errors += 1
		if g_first_val_len == 0 && data != nil && data.pMessage != nil {
			msg := string(data.pMessage)
			n := min(len(msg), len(g_first_val_msg))
			copy(g_first_val_msg[:n], msg[:n])
			g_first_val_len = n
		}
		context = runtime.default_context()
		if data != nil && data.pMessage != nil do fmt.eprintln("[VK ERROR]", data.pMessage)
	} else if .WARNING in severity {
		g_val_warns += 1
	}
	return false
}

@(private = "file")
find_mem_type :: proc(props: ^vk.PhysicalDeviceMemoryProperties, bits: u32, req: vk.MemoryPropertyFlags) -> (u32, bool) {
	for i: u32 = 0; i < props.memoryTypeCount; i += 1 {
		if (bits & (1 << i)) == 0 do continue
		if req <= props.memoryTypes[i].propertyFlags do return i, true
	}
	return 0, false
}

@(private = "file")
has_inst_layer :: proc(name: string) -> bool {
	cnt: u32
	if vk.EnumerateInstanceLayerProperties(&cnt, nil) != .SUCCESS || cnt == 0 do return false
	ls := make([]vk.LayerProperties, cnt, context.temp_allocator)
	if vk.EnumerateInstanceLayerProperties(&cnt, raw_data(ls)) != .SUCCESS do return false
	for &l in ls {
		if strings.string_from_null_terminated_ptr(cast([^]u8)&l.layerName[0], len(l.layerName)) == name do return true
	}
	return false
}

@(private = "file")
has_dev_ext :: proc(pd: vk.PhysicalDevice, name: string) -> bool {
	cnt: u32
	if vk.EnumerateDeviceExtensionProperties(pd, nil, &cnt, nil) != .SUCCESS || cnt == 0 do return false
	es := make([]vk.ExtensionProperties, cnt, context.temp_allocator)
	if vk.EnumerateDeviceExtensionProperties(pd, nil, &cnt, raw_data(es)) != .SUCCESS do return false
	for &e in es {
		if strings.string_from_null_terminated_ptr(cast([^]u8)&e.extensionName[0], len(e.extensionName)) == name do return true
	}
	return false
}

vk_context_init :: proc(enable_validation := false) -> (ctx: ^Vk_Context, err: Nli_Error) {
	ctx = new(Vk_Context)
	lib, ok := dynlib.load_library("vulkan-1.dll")
	if !ok { free(ctx); return nil, .Vulkan_Load }
	ctx.lib = lib
	defer if err != .None { vk_context_destroy(ctx); ctx = nil }

	gp, gp_ok := dynlib.symbol_address(lib, "vkGetInstanceProcAddr")
	if !gp_ok || gp == nil do return ctx, .Vulkan_Load
	vk.load_proc_addresses_global(gp)

	app := vk.ApplicationInfo{
		sType              = .APPLICATION_INFO,
		pApplicationName   = "bionic-nli",
		applicationVersion = vk.MAKE_VERSION(0, 1, 0),
		pEngineName        = "orraea-bionic-nli",
		engineVersion      = vk.MAKE_VERSION(0, 1, 0),
		apiVersion         = vk.API_VERSION_1_3,
	}
	i_exts := make([dynamic]cstring, 0, 4, context.temp_allocator)
	i_lyrs := make([dynamic]cstring, 0, 2, context.temp_allocator)
	use_val := enable_validation && has_inst_layer("VK_LAYER_KHRONOS_validation")
	if use_val {
		append(&i_lyrs, cstring("VK_LAYER_KHRONOS_validation"))
		append(&i_exts, cstring(vk.EXT_DEBUG_UTILS_EXTENSION_NAME))
	}
	ici := vk.InstanceCreateInfo{
		sType                   = .INSTANCE_CREATE_INFO,
		pApplicationInfo        = &app,
		enabledLayerCount       = u32(len(i_lyrs)),
		ppEnabledLayerNames     = len(i_lyrs) > 0 ? raw_data(i_lyrs) : nil,
		enabledExtensionCount   = u32(len(i_exts)),
		ppEnabledExtensionNames = len(i_exts) > 0 ? raw_data(i_exts) : nil,
	}
	if vk.CreateInstance(&ici, nil, &ctx.instance) != .SUCCESS do return ctx, .Vulkan_Instance
	vk.load_proc_addresses_instance(ctx.instance)

	if use_val {
		vk_validation_reset()
		ctx.caps.validation_enabled = true
		dci := vk.DebugUtilsMessengerCreateInfoEXT{
			sType           = .DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
			messageSeverity = {.ERROR, .WARNING},
			messageType     = {.GENERAL, .VALIDATION, .PERFORMANCE},
			pfnUserCallback = vk_debug_callback,
		}
		_ = vk.CreateDebugUtilsMessengerEXT(ctx.instance, &dci, nil, &ctx.debug_messenger)
	}

	pd_cnt: u32
	if vk.EnumeratePhysicalDevices(ctx.instance, &pd_cnt, nil) != .SUCCESS || pd_cnt == 0 do return ctx, .Vulkan_Device
	pds := make([]vk.PhysicalDevice, pd_cnt, context.temp_allocator)
	if vk.EnumeratePhysicalDevices(ctx.instance, &pd_cnt, raw_data(pds)) != .SUCCESS do return ctx, .Vulkan_Device

	best_pd: vk.PhysicalDevice
	best_score: u64 = 0
	for pd in pds {
		pr: vk.PhysicalDeviceProperties
		vk.GetPhysicalDeviceProperties(pd, &pr)
		if pr.apiVersion < vk.API_VERSION_1_3 do continue
		mp: vk.PhysicalDeviceMemoryProperties
		vk.GetPhysicalDeviceMemoryProperties(pd, &mp)
		vram: u64 = 0
		for i: u32 = 0; i < mp.memoryHeapCount; i += 1 {
			if .DEVICE_LOCAL in mp.memoryHeaps[i].flags do vram += u64(mp.memoryHeaps[i].size)
		}
		score := vram + (pr.deviceType == .DISCRETE_GPU ? u64(1) << 50 : 0)
		if score > best_score { best_score = score; best_pd = pd }
	}
	if best_pd == nil do return ctx, .Vulkan_Device
	ctx.phys_device = best_pd

	sgp := vk.PhysicalDeviceSubgroupProperties{sType = .PHYSICAL_DEVICE_SUBGROUP_PROPERTIES}
	v13p := vk.PhysicalDeviceVulkan13Properties{sType = .PHYSICAL_DEVICE_VULKAN_1_3_PROPERTIES, pNext = &sgp}
	pr2 := vk.PhysicalDeviceProperties2{sType = .PHYSICAL_DEVICE_PROPERTIES_2, pNext = &v13p}
	vk.GetPhysicalDeviceProperties2(best_pd, &pr2)
	vk.GetPhysicalDeviceMemoryProperties(best_pd, &ctx.mem_props)

	p := &pr2.properties
	dname := strings.string_from_null_terminated_ptr(cast([^]u8)&p.deviceName[0], len(p.deviceName))
	ctx.caps.device_name_len = copy(ctx.caps.device_name[:], dname)
	ctx.caps.api_version = p.apiVersion
	ctx.caps.driver_version = p.driverVersion
	ctx.caps.vendor_id = p.vendorID
	ctx.caps.device_id = p.deviceID
	ctx.caps.max_storage_range = u64(p.limits.maxStorageBufferRange)
	ctx.caps.max_push_const_bytes = p.limits.maxPushConstantsSize
	ctx.caps.timestamp_period_ns = p.limits.timestampPeriod
	ctx.caps.subgroup_size = sgp.subgroupSize
	ctx.caps.min_subgroup_size = v13p.minSubgroupSize
	ctx.caps.max_subgroup_size = v13p.maxSubgroupSize
	for i: u32 = 0; i < ctx.mem_props.memoryHeapCount; i += 1 {
		if .DEVICE_LOCAL in ctx.mem_props.memoryHeaps[i].flags do ctx.caps.vram_bytes += u64(ctx.mem_props.memoryHeaps[i].size)
	}

	coop_ext := has_dev_ext(best_pd, vk.KHR_COOPERATIVE_MATRIX_EXTENSION_NAME)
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
	ctx.caps.coop_matrix = coop_ext && bool(f_coop.cooperativeMatrix)
	ctx.caps.coop_matrix2_enabled = false // explicitly OFF

	// Probe exact 16x16x16 FP16 + FP16 -> FP32 subgroup cooperative matrix support
	if ctx.caps.coop_matrix {
		cnt: u32 = 0
		if vk.GetPhysicalDeviceCooperativeMatrixPropertiesKHR(best_pd, &cnt, nil) == .SUCCESS && cnt > 0 {
			cm_props := make([]vk.CooperativeMatrixPropertiesKHR, cnt, context.temp_allocator)
			for &cp in cm_props do cp.sType = .COOPERATIVE_MATRIX_PROPERTIES_KHR
			if vk.GetPhysicalDeviceCooperativeMatrixPropertiesKHR(best_pd, &cnt, raw_data(cm_props)) == .SUCCESS {
				for &cp in cm_props {
					if cp.MSize == 16 && cp.NSize == 16 && cp.KSize == 16 &&
					   cp.AType == .FLOAT16 && cp.BType == .FLOAT16 &&
					   cp.CType == .FLOAT32 && cp.ResultType == .FLOAT32 &&
					   cp.scope == .SUBGROUP {
						ctx.caps.coop_matrix_16x16x16 = true
						break
					}
				}
			}
		}
	}

	if !ctx.caps.bda || !ctx.caps.float16 || !ctx.caps.int8 || !ctx.caps.storage_8bit ||
	   !ctx.caps.storage_16bit || !ctx.caps.scalar_block_layout || !ctx.caps.sync2 {
		return ctx, .Vulkan_Missing_Feature
	}

	qf_cnt: u32
	vk.GetPhysicalDeviceQueueFamilyProperties(best_pd, &qf_cnt, nil)
	qfs := make([]vk.QueueFamilyProperties, qf_cnt, context.temp_allocator)
	vk.GetPhysicalDeviceQueueFamilyProperties(best_pd, &qf_cnt, raw_data(qfs))
	chosen := ~u32(0)
	for qf, qi in qfs {
		if .COMPUTE in qf.queueFlags {
			if !(.GRAPHICS in qf.queueFlags) { chosen = u32(qi); break }
			if chosen == ~u32(0) do chosen = u32(qi)
		}
	}
	if chosen == ~u32(0) do return ctx, .Vulkan_Device
	ctx.queue_family = chosen

	dev_exts := make([dynamic]cstring, 0, 2, context.temp_allocator)
	en_coop := vk.PhysicalDeviceCooperativeMatrixFeaturesKHR{
		sType             = .PHYSICAL_DEVICE_COOPERATIVE_MATRIX_FEATURES_KHR,
		cooperativeMatrix = b32(ctx.caps.coop_matrix_16x16x16),
	}
	if ctx.caps.coop_matrix_16x16x16 {
		append(&dev_exts, cstring(vk.KHR_COOPERATIVE_MATRIX_EXTENSION_NAME))
	}
	en_11 := vk.PhysicalDeviceVulkan11Features{
		sType                    = .PHYSICAL_DEVICE_VULKAN_1_1_FEATURES,
		pNext                    = ctx.caps.coop_matrix_16x16x16 ? &en_coop : nil,
		storageBuffer16BitAccess = true,
	}
	en_12 := vk.PhysicalDeviceVulkan12Features{
		sType                      = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
		pNext                      = &en_11,
		storageBuffer8BitAccess    = true,
		shaderFloat16              = true,
		shaderInt8                 = true,
		scalarBlockLayout          = true,
		bufferDeviceAddress        = true,
		vulkanMemoryModel          = b32(f12.vulkanMemoryModel),
	}
	en_13 := vk.PhysicalDeviceVulkan13Features{
		sType               = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
		pNext               = &en_12,
		synchronization2    = true,
		subgroupSizeControl = f13.subgroupSizeControl,
	}
	en_core := vk.PhysicalDeviceFeatures{
		shaderInt64 = feats2.features.shaderInt64,
		shaderInt16 = feats2.features.shaderInt16,
	}
	if !en_core.shaderInt64 || !en_core.shaderInt16 do return ctx, .Vulkan_Missing_Feature

	prio: f32 = 1.0
	qci := vk.DeviceQueueCreateInfo{sType = .DEVICE_QUEUE_CREATE_INFO, queueFamilyIndex = chosen, queueCount = 1, pQueuePriorities = &prio}
	dci := vk.DeviceCreateInfo{
		sType                   = .DEVICE_CREATE_INFO,
		pNext                   = &en_13,
		queueCreateInfoCount    = 1,
		pQueueCreateInfos       = &qci,
		enabledExtensionCount   = u32(len(dev_exts)),
		ppEnabledExtensionNames = len(dev_exts) > 0 ? raw_data(dev_exts) : nil,
		pEnabledFeatures        = &en_core,
	}
	if vk.CreateDevice(best_pd, &dci, nil, &ctx.device) != .SUCCESS do return ctx, .Vulkan_Device
	vk.load_proc_addresses_device(ctx.device)
	vk.GetDeviceQueue(ctx.device, chosen, 0, &ctx.queue)

	cpci := vk.CommandPoolCreateInfo{sType = .COMMAND_POOL_CREATE_INFO, flags = {.RESET_COMMAND_BUFFER}, queueFamilyIndex = chosen}
	if vk.CreateCommandPool(ctx.device, &cpci, nil, &ctx.cmd_pool) != .SUCCESS do return ctx, .Vulkan_Alloc
	cbs: [2]vk.CommandBuffer
	cbai := vk.CommandBufferAllocateInfo{sType = .COMMAND_BUFFER_ALLOCATE_INFO, commandPool = ctx.cmd_pool, level = .PRIMARY, commandBufferCount = 2}
	if vk.AllocateCommandBuffers(ctx.device, &cbai, &cbs[0]) != .SUCCESS do return ctx, .Vulkan_Alloc
	ctx.cmd_buf = cbs[0]
	ctx.copy_cmd_buf = cbs[1]

	fci := vk.FenceCreateInfo{sType = .FENCE_CREATE_INFO}
	if vk.CreateFence(ctx.device, &fci, nil, &ctx.fence) != .SUCCESS do return ctx, .Vulkan_Alloc

	ctx.query_cap = 16
	qpci := vk.QueryPoolCreateInfo{sType = .QUERY_POOL_CREATE_INFO, queryType = .TIMESTAMP, queryCount = ctx.query_cap}
	if vk.CreateQueryPool(ctx.device, &qpci, nil, &ctx.query_pool) != .SUCCESS {
		ctx.query_pool = 0; ctx.query_cap = 0
	}

	sb, serr := vk_buffer_create(ctx, STAGING_RING_BYTES, {.TRANSFER_SRC, .TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT}, false)
	if serr != .None do return ctx, serr
	mp: rawptr
	if vk.MapMemory(ctx.device, sb.memory, 0, vk.DeviceSize(STAGING_RING_BYTES), {}, &mp) != .SUCCESS {
		vk_buffer_destroy(ctx, &sb); return ctx, .Vulkan_Alloc
	}
	sb.mapped = cast([^]u8)mp
	ctx.staging = sb
	return ctx, .None
}

vk_context_destroy :: proc(ctx: ^Vk_Context) {
	if ctx == nil do return
	if ctx.device != nil {
		_ = vk.DeviceWaitIdle(ctx.device)
		vk_buffer_destroy(ctx, &ctx.staging)
		if ctx.query_pool != 0 do vk.DestroyQueryPool(ctx.device, ctx.query_pool, nil)
		if ctx.fence != 0 do vk.DestroyFence(ctx.device, ctx.fence, nil)
		if ctx.cmd_pool != 0 do vk.DestroyCommandPool(ctx.device, ctx.cmd_pool, nil)
		vk.DestroyDevice(ctx.device, nil)
	}
	if ctx.debug_messenger != 0 && ctx.instance != nil do vk.DestroyDebugUtilsMessengerEXT(ctx.instance, ctx.debug_messenger, nil)
	if ctx.instance != nil do vk.DestroyInstance(ctx.instance, nil)
	if ctx.lib != nil do dynlib.unload_library(ctx.lib)
	free(ctx)
}

vk_buffer_create :: proc(ctx: ^Vk_Context, size: u64, usage: vk.BufferUsageFlags, mem_props: vk.MemoryPropertyFlags, use_bda: bool) -> (buf: Vk_Buffer, err: Nli_Error) {
	alloc_sz := max(size, u64(256))
	u := usage
	if use_bda do u |= {.SHADER_DEVICE_ADDRESS}
	bci := vk.BufferCreateInfo{sType = .BUFFER_CREATE_INFO, size = vk.DeviceSize(alloc_sz), usage = u, sharingMode = .EXCLUSIVE}
	if vk.CreateBuffer(ctx.device, &bci, nil, &buf.handle) != .SUCCESS do return {}, .Vulkan_Alloc
	reqs: vk.MemoryRequirements
	vk.GetBufferMemoryRequirements(ctx.device, buf.handle, &reqs)
	mt, ok := find_mem_type(&ctx.mem_props, reqs.memoryTypeBits, mem_props)
	if !ok { vk.DestroyBuffer(ctx.device, buf.handle, nil); return {}, .Vulkan_Alloc }
	af := vk.MemoryAllocateFlagsInfo{sType = .MEMORY_ALLOCATE_FLAGS_INFO, flags = use_bda ? {.DEVICE_ADDRESS} : {}}
	mai := vk.MemoryAllocateInfo{sType = .MEMORY_ALLOCATE_INFO, pNext = use_bda ? &af : nil, allocationSize = reqs.size, memoryTypeIndex = mt}
	if vk.AllocateMemory(ctx.device, &mai, nil, &buf.memory) != .SUCCESS { vk.DestroyBuffer(ctx.device, buf.handle, nil); return {}, .Vulkan_Alloc }
	if vk.BindBufferMemory(ctx.device, buf.handle, buf.memory, 0) != .SUCCESS {
		vk.FreeMemory(ctx.device, buf.memory, nil); vk.DestroyBuffer(ctx.device, buf.handle, nil); return {}, .Vulkan_Alloc
	}
	buf.size = alloc_sz
	if use_bda {
		dai := vk.BufferDeviceAddressInfo{sType = .BUFFER_DEVICE_ADDRESS_INFO, buffer = buf.handle}
		buf.addr = u64(vk.GetBufferDeviceAddress(ctx.device, &dai))
	}
	return buf, .None
}

vk_buffer_destroy :: proc(ctx: ^Vk_Context, buf: ^Vk_Buffer) {
	if buf.handle != 0 {
		if buf.mapped != nil { vk.UnmapMemory(ctx.device, buf.memory); buf.mapped = nil }
		vk.DestroyBuffer(ctx.device, buf.handle, nil)
	}
	if buf.memory != 0 do vk.FreeMemory(ctx.device, buf.memory, nil)
	buf^ = {}
}

vk_submit_and_wait :: proc(ctx: ^Vk_Context, cmd: vk.CommandBuffer) -> Nli_Error {
	c := cmd
	_ = vk.ResetFences(ctx.device, 1, &ctx.fence)
	si := vk.SubmitInfo{sType = .SUBMIT_INFO, commandBufferCount = 1, pCommandBuffers = &c}
	if vk.QueueSubmit(ctx.queue, 1, &si, ctx.fence) != .SUCCESS do return .Vulkan_Submit
	if vk.WaitForFences(ctx.device, 1, &ctx.fence, true, ~u64(0)) != .SUCCESS do return .Vulkan_Submit
	return .None
}

vk_barrier_compute :: #force_inline proc(cmd: vk.CommandBuffer) {
	mb := vk.MemoryBarrier2{
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER, .COPY},
		srcAccessMask = {.SHADER_WRITE, .TRANSFER_WRITE},
		dstStageMask  = {.COMPUTE_SHADER, .COPY},
		dstAccessMask = {.SHADER_READ, .SHADER_WRITE, .TRANSFER_READ, .TRANSFER_WRITE},
	}
	dep := vk.DependencyInfo{sType = .DEPENDENCY_INFO, memoryBarrierCount = 1, pMemoryBarriers = &mb}
	vk.CmdPipelineBarrier2(cmd, &dep)
}

vk_copy_to_device :: proc(ctx: ^Vk_Context, dst: vk.Buffer, dst_off: u64, src: []u8) -> Nli_Error {
	rem := u64(len(src)); off := u64(0)
	for rem > 0 {
		chunk := min(rem, STAGING_RING_BYTES)
		runtime.mem_copy(ctx.staging.mapped, raw_data(src[off:]), int(chunk))
		_ = vk.ResetCommandBuffer(ctx.copy_cmd_buf, {})
		bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
		if vk.BeginCommandBuffer(ctx.copy_cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
		reg := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(dst_off + off), size = vk.DeviceSize(chunk)}
		vk.CmdCopyBuffer(ctx.copy_cmd_buf, ctx.staging.handle, dst, 1, &reg)
		if vk.EndCommandBuffer(ctx.copy_cmd_buf) != .SUCCESS do return .Vulkan_Submit
		if err := vk_submit_and_wait(ctx, ctx.copy_cmd_buf); err != .None do return err
		off += chunk; rem -= chunk
	}
	return .None
}

vk_copy_from_device :: proc(ctx: ^Vk_Context, src: vk.Buffer, src_off: u64, dst: []u8) -> Nli_Error {
	rem := u64(len(dst)); off := u64(0)
	for rem > 0 {
		chunk := min(rem, STAGING_RING_BYTES)
		_ = vk.ResetCommandBuffer(ctx.copy_cmd_buf, {})
		bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
		if vk.BeginCommandBuffer(ctx.copy_cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
		reg := vk.BufferCopy{srcOffset = vk.DeviceSize(src_off + off), dstOffset = 0, size = vk.DeviceSize(chunk)}
		vk.CmdCopyBuffer(ctx.copy_cmd_buf, src, ctx.staging.handle, 1, &reg)
		if vk.EndCommandBuffer(ctx.copy_cmd_buf) != .SUCCESS do return .Vulkan_Submit
		if err := vk_submit_and_wait(ctx, ctx.copy_cmd_buf); err != .None do return err
		runtime.mem_copy(raw_data(dst[off:]), ctx.staging.mapped, int(chunk))
		off += chunk; rem -= chunk
	}
	return .None
}
