package hephaestus

// ============================================================================
// HEPHAESTUS-a001 · H01 IGNITION + H02 ANVIL
// Standalone raw vendor:vulkan 1.3 compute runtime (zero edits to bionic-audio!).
// Supports: device caps atlas, VK_EXT_memory_budget, pipeline cache, reusable
// descriptor pool (3-storage-buffer layout), command-buffer reuse, staging
// upload/download, Synchronization2 barriers, GPU hardware timestamps,
// resource-budget enforcement, allocation accounting, validation error capture.
// Zero `do` keyword.
// ============================================================================

import "base:runtime"
import "core:dynlib"
import "core:fmt"
import "core:os"
import "core:strings"
import vk "vendor:vulkan"

Heph_Buffer :: struct {
	handle:    vk.Buffer,
	memory:    vk.DeviceMemory,
	size:      u64,
	mapped:    [^]u8,
	is_device: bool,
}

Heph_Pipeline :: struct {
	module: vk.ShaderModule,
	pipe:   vk.Pipeline,
}

Push_Params :: struct {
	n:     u32,
	p0:    u32,
	p1:    u32,
	p2:    u32,
	p3:    u32,
	p4:    u32,
	p5:    u32,
	p6:    u32,
}
#assert(size_of(Push_Params) == 32)

Heph_Vk_Ctx :: struct {
	lib:               dynlib.Library,
	instance:          vk.Instance,
	debug_messenger:   vk.DebugUtilsMessengerEXT,
	phys_device:       vk.PhysicalDevice,
	device:            vk.Device,
	queue:             vk.Queue,
	cmd_pool:          vk.CommandPool,
	cmd_buf:           vk.CommandBuffer,
	fence:             vk.Fence,
	query_pool:        vk.QueryPool,
	pipe_cache:        vk.PipelineCache,
	desc_layout:       vk.DescriptorSetLayout,
	pipe_layout:       vk.PipelineLayout,
	desc_pool:         vk.DescriptorPool,
	desc_set:          vk.DescriptorSet,
	mem_props:         vk.PhysicalDeviceMemoryProperties,
	caps:              Gpu_Caps_Atlas,
	// Accounting & budgets (H02)
	device_budget_b:   u64,
	alloc_count:       u64,
	free_count:        u64,
	live_device_b:     u64,
	live_host_b:       u64,
	peak_device_b:     u64,
	peak_host_b:       u64,
	dispatch_count:    u64,
	device_lost:       bool,
}

@(private = "file") g_val_errors: u32
@(private = "file") g_val_warns: u32
@(private = "file") g_first_msg: [256]u8
@(private = "file") g_first_len: int

heph_val_errors :: proc() -> u32 { return g_val_errors }
heph_val_warnings :: proc() -> u32 { return g_val_warns }
heph_val_first_msg :: proc() -> string { return string(g_first_msg[:g_first_len]) }

@(private = "file")
heph_debug_cb :: proc "system" (
	severity: vk.DebugUtilsMessageSeverityFlagsEXT,
	types: vk.DebugUtilsMessageTypeFlagsEXT,
	data: ^vk.DebugUtilsMessengerCallbackDataEXT,
	userdata: rawptr,
) -> b32 {
	_ = types; _ = userdata
	if .ERROR in severity {
		g_val_errors += 1
		if g_first_len == 0 && data != nil && data.pMessage != nil {
			msg := string(data.pMessage)
			n := min(len(msg), len(g_first_msg))
			copy(g_first_msg[:n], msg[:n])
			g_first_len = n
		}
		context = runtime.default_context()
		if data != nil && data.pMessage != nil {
			fmt.eprintln("[HEPH VK ERROR]", data.pMessage)
		}
	} else if .WARNING in severity {
		g_val_warns += 1
	}
	return false
}

@(private = "file")
find_mem_type :: proc(props: ^vk.PhysicalDeviceMemoryProperties, type_bits: u32, req: vk.MemoryPropertyFlags) -> (u32, bool) {
	for i: u32 = 0; i < props.memoryTypeCount; i += 1 {
		if (type_bits & (1 << i)) == 0 { continue }
		if req <= props.memoryTypes[i].propertyFlags { return i, true }
	}
	return 0, false
}

@(private = "file")
has_layer :: proc(name: string) -> bool {
	cnt: u32
	if vk.EnumerateInstanceLayerProperties(&cnt, nil) != .SUCCESS || cnt == 0 { return false }
	layers := make([]vk.LayerProperties, cnt, context.temp_allocator)
	if vk.EnumerateInstanceLayerProperties(&cnt, raw_data(layers)) != .SUCCESS { return false }
	for &l in layers {
		ln := strings.string_from_null_terminated_ptr(cast([^]u8)&l.layerName[0], len(l.layerName))
		if ln == name { return true }
	}
	return false
}

@(private = "file")
has_dev_ext :: proc(pd: vk.PhysicalDevice, name: string) -> bool {
	cnt: u32
	if vk.EnumerateDeviceExtensionProperties(pd, nil, &cnt, nil) != .SUCCESS || cnt == 0 { return false }
	exts := make([]vk.ExtensionProperties, cnt, context.temp_allocator)
	if vk.EnumerateDeviceExtensionProperties(pd, nil, &cnt, raw_data(exts)) != .SUCCESS { return false }
	for &e in exts {
		en := strings.string_from_null_terminated_ptr(cast([^]u8)&e.extensionName[0], len(e.extensionName))
		if en == name { return true }
	}
	return false
}

heph_vk_init :: proc(enable_validation := true, mem_budget_bytes: u64 = 2 * 1024 * 1024 * 1024) -> (ctx: ^Heph_Vk_Ctx, err: Heph_Error) {
	g_val_errors = 0; g_val_warns = 0; g_first_len = 0
	ctx = new(Heph_Vk_Ctx)
	ctx.device_budget_b = mem_budget_bytes
	lib, ok := dynlib.load_library("vulkan-1.dll")
	if !ok { free(ctx); return nil, .Vulkan_Load }
	ctx.lib = lib
	defer if err != .None { heph_vk_destroy(ctx); ctx = nil }

	gp, gp_ok := dynlib.symbol_address(lib, "vkGetInstanceProcAddr")
	if !gp_ok || gp == nil { return ctx, .Vulkan_Load }
	vk.load_proc_addresses_global(gp)

	app := vk.ApplicationInfo{
		sType = .APPLICATION_INFO, pApplicationName = "hephaestus-a001",
		applicationVersion = vk.MAKE_VERSION(0, 1, 0),
		pEngineName = "orraea-hephaestus", engineVersion = vk.MAKE_VERSION(0, 1, 0),
		apiVersion = vk.API_VERSION_1_3,
	}
	exts := make([dynamic]cstring, 0, 4, context.temp_allocator)
	layers := make([dynamic]cstring, 0, 2, context.temp_allocator)
	use_val := enable_validation && has_layer("VK_LAYER_KHRONOS_validation")
	if use_val {
		append(&layers, cstring("VK_LAYER_KHRONOS_validation"))
		append(&exts, cstring(vk.EXT_DEBUG_UTILS_EXTENSION_NAME))
	}
	ici := vk.InstanceCreateInfo{
		sType = .INSTANCE_CREATE_INFO, pApplicationInfo = &app,
		enabledLayerCount = u32(len(layers)), ppEnabledLayerNames = raw_data(layers) if len(layers) > 0 else nil,
		enabledExtensionCount = u32(len(exts)), ppEnabledExtensionNames = raw_data(exts) if len(exts) > 0 else nil,
	}
	if vk.CreateInstance(&ici, nil, &ctx.instance) != .SUCCESS { return ctx, .Vulkan_Instance }
	vk.load_proc_addresses_instance(ctx.instance)
	if use_val {
		ctx.caps.validation_enabled = true
		dm := vk.DebugUtilsMessengerCreateInfoEXT{
			sType = .DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
			messageSeverity = {.ERROR, .WARNING},
			messageType = {.GENERAL, .VALIDATION, .PERFORMANCE},
			pfnUserCallback = heph_debug_cb,
		}
		_ = vk.CreateDebugUtilsMessengerEXT(ctx.instance, &dm, nil, &ctx.debug_messenger)
	}

	pd_cnt: u32
	if vk.EnumeratePhysicalDevices(ctx.instance, &pd_cnt, nil) != .SUCCESS || pd_cnt == 0 { return ctx, .Vulkan_Device }
	pds := make([]vk.PhysicalDevice, pd_cnt, context.temp_allocator)
	if vk.EnumeratePhysicalDevices(ctx.instance, &pd_cnt, raw_data(pds)) != .SUCCESS { return ctx, .Vulkan_Device }

	best: vk.PhysicalDevice; best_sc: u64 = 0
	for pd in pds {
		pr: vk.PhysicalDeviceProperties
		vk.GetPhysicalDeviceProperties(pd, &pr)
		if pr.apiVersion < vk.API_VERSION_1_3 { continue }
		mp: vk.PhysicalDeviceMemoryProperties
		vk.GetPhysicalDeviceMemoryProperties(pd, &mp)
		vram: u64 = 0
		for i: u32 = 0; i < mp.memoryHeapCount; i += 1 {
			if .DEVICE_LOCAL in mp.memoryHeaps[i].flags { vram += u64(mp.memoryHeaps[i].size) }
		}
		sc := vram + (u64(1) << 50 if pr.deviceType == .DISCRETE_GPU else 0)
		if sc > best_sc { best_sc = sc; best = pd }
	}
	if best == nil { return ctx, .Vulkan_Device }
	ctx.phys_device = best

	// H01 full capability query
	sg := vk.PhysicalDeviceSubgroupProperties{sType = .PHYSICAL_DEVICE_SUBGROUP_PROPERTIES}
	v13p := vk.PhysicalDeviceVulkan13Properties{sType = .PHYSICAL_DEVICE_VULKAN_1_3_PROPERTIES, pNext = &sg}
	pr2 := vk.PhysicalDeviceProperties2{sType = .PHYSICAL_DEVICE_PROPERTIES_2, pNext = &v13p}
	vk.GetPhysicalDeviceProperties2(best, &pr2)

	has_mb := has_dev_ext(best, vk.EXT_MEMORY_BUDGET_EXTENSION_NAME)
	mbp := vk.PhysicalDeviceMemoryBudgetPropertiesEXT{sType = .PHYSICAL_DEVICE_MEMORY_BUDGET_PROPERTIES_EXT}
	mp2 := vk.PhysicalDeviceMemoryProperties2{sType = .PHYSICAL_DEVICE_MEMORY_PROPERTIES_2, pNext = &mbp if has_mb else nil}
	vk.GetPhysicalDeviceMemoryProperties2(best, &mp2)
	ctx.mem_props = mp2.memoryProperties

	p := &pr2.properties
	dname := strings.string_from_null_terminated_ptr(cast([^]u8)&p.deviceName[0], len(p.deviceName))
	ctx.caps.device_name_len = copy(ctx.caps.device_name[:], dname)
	ctx.caps.vendor_id = p.vendorID; ctx.caps.device_id = p.deviceID
	ctx.caps.api_version = p.apiVersion; ctx.caps.driver_version = p.driverVersion
	ctx.caps.is_discrete = (p.deviceType == .DISCRETE_GPU)
	ctx.caps.subgroup_size = sg.subgroupSize
	ctx.caps.min_subgroup_size = v13p.minSubgroupSize
	ctx.caps.max_subgroup_size = v13p.maxSubgroupSize
	ctx.caps.subgroup_ops_mask = transmute(u32)sg.supportedOperations
	ctx.caps.max_storage_range = u64(p.limits.maxStorageBufferRange)
	ctx.caps.max_push_const = p.limits.maxPushConstantsSize
	ctx.caps.max_wg_invocations = p.limits.maxComputeWorkGroupInvocations
	ctx.caps.max_wg_size_x = p.limits.maxComputeWorkGroupSize[0]
	ctx.caps.max_shared_mem_bytes = p.limits.maxComputeSharedMemorySize
	ctx.caps.timestamp_period_ns = p.limits.timestampPeriod
	ctx.caps.timestamps_supported = bool(p.limits.timestampComputeAndGraphics)
	ctx.caps.has_memory_budget = has_mb
	for i: u32 = 0; i < ctx.mem_props.memoryHeapCount; i += 1 {
		if .DEVICE_LOCAL in ctx.mem_props.memoryHeaps[i].flags {
			ctx.caps.device_local_bytes += u64(ctx.mem_props.memoryHeaps[i].size)
			if has_mb { ctx.caps.heap_budget_bytes += u64(mbp.heapBudget[i]) }
		} else {
			ctx.caps.host_visible_bytes += u64(ctx.mem_props.memoryHeaps[i].size)
		}
	}

	f13 := vk.PhysicalDeviceVulkan13Features{sType = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES}
	f12 := vk.PhysicalDeviceVulkan12Features{sType = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, pNext = &f13}
	f11 := vk.PhysicalDeviceVulkan11Features{sType = .PHYSICAL_DEVICE_VULKAN_1_1_FEATURES, pNext = &f12}
	f2 := vk.PhysicalDeviceFeatures2{sType = .PHYSICAL_DEVICE_FEATURES_2, pNext = &f11}
	vk.GetPhysicalDeviceFeatures2(best, &f2)
	ctx.caps.has_int8 = bool(f12.shaderInt8)
	ctx.caps.has_int16 = bool(f2.features.shaderInt16)
	ctx.caps.has_int64 = bool(f2.features.shaderInt64)
	ctx.caps.has_storage_8bit = bool(f12.storageBuffer8BitAccess)
	ctx.caps.has_storage_16bit = bool(f11.storageBuffer16BitAccess)
	ctx.caps.has_bda = bool(f12.bufferDeviceAddress)
	ctx.caps.has_sync2 = bool(f13.synchronization2)
	ctx.caps.has_dp4a = bool(f13.shaderIntegerDotProduct)
	ctx.caps.has_scalar_layout = bool(f12.scalarBlockLayout)
	ctx.caps.has_shared_int64_atom = bool(f12.shaderSharedInt64Atomics)
	if !ctx.caps.has_sync2 || !ctx.caps.has_int64 { return ctx, .Vulkan_Feature }

	qf_cnt: u32
	vk.GetPhysicalDeviceQueueFamilyProperties(best, &qf_cnt, nil)
	qfs := make([]vk.QueueFamilyProperties, qf_cnt, context.temp_allocator)
	vk.GetPhysicalDeviceQueueFamilyProperties(best, &qf_cnt, raw_data(qfs))
	cqf := ~u32(0); tqf := ~u32(0)
	for qf, qi in qfs {
		if .COMPUTE in qf.queueFlags {
			if !(.GRAPHICS in qf.queueFlags) { cqf = u32(qi) }
			else if cqf == ~u32(0) { cqf = u32(qi) }
		}
		if .TRANSFER in qf.queueFlags && !(.COMPUTE in qf.queueFlags) && !(.GRAPHICS in qf.queueFlags) {
			tqf = u32(qi)
		}
	}
	if cqf == ~u32(0) { return ctx, .Vulkan_Device }
	ctx.caps.compute_qf = cqf
	ctx.caps.transfer_qf = tqf if tqf != ~u32(0) else cqf
	ctx.caps.has_async_transfer = (tqf != ~u32(0))

	en11 := vk.PhysicalDeviceVulkan11Features{sType = .PHYSICAL_DEVICE_VULKAN_1_1_FEATURES, storageBuffer16BitAccess = f11.storageBuffer16BitAccess}
	en12 := vk.PhysicalDeviceVulkan12Features{sType = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, pNext = &en11, storageBuffer8BitAccess = f12.storageBuffer8BitAccess, shaderInt8 = f12.shaderInt8, scalarBlockLayout = f12.scalarBlockLayout, bufferDeviceAddress = f12.bufferDeviceAddress}
	en13 := vk.PhysicalDeviceVulkan13Features{sType = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES, pNext = &en12, synchronization2 = true, shaderIntegerDotProduct = f13.shaderIntegerDotProduct}
	encore := vk.PhysicalDeviceFeatures{shaderInt64 = f2.features.shaderInt64, shaderInt16 = f2.features.shaderInt16}
	prio: f32 = 1.0
	qci := vk.DeviceQueueCreateInfo{sType = .DEVICE_QUEUE_CREATE_INFO, queueFamilyIndex = cqf, queueCount = 1, pQueuePriorities = &prio}
	dci := vk.DeviceCreateInfo{sType = .DEVICE_CREATE_INFO, pNext = &en13, queueCreateInfoCount = 1, pQueueCreateInfos = &qci, pEnabledFeatures = &encore}
	if vk.CreateDevice(best, &dci, nil, &ctx.device) != .SUCCESS { return ctx, .Vulkan_Device }
	vk.load_proc_addresses_device(ctx.device)
	vk.GetDeviceQueue(ctx.device, cqf, 0, &ctx.queue)

	cpci := vk.CommandPoolCreateInfo{sType = .COMMAND_POOL_CREATE_INFO, flags = {.RESET_COMMAND_BUFFER}, queueFamilyIndex = cqf}
	if vk.CreateCommandPool(ctx.device, &cpci, nil, &ctx.cmd_pool) != .SUCCESS { return ctx, .Vulkan_Device }
	cbai := vk.CommandBufferAllocateInfo{sType = .COMMAND_BUFFER_ALLOCATE_INFO, commandPool = ctx.cmd_pool, level = .PRIMARY, commandBufferCount = 1}
	if vk.AllocateCommandBuffers(ctx.device, &cbai, &ctx.cmd_buf) != .SUCCESS { return ctx, .Vulkan_Device }
	fci := vk.FenceCreateInfo{sType = .FENCE_CREATE_INFO}
	if vk.CreateFence(ctx.device, &fci, nil, &ctx.fence) != .SUCCESS { return ctx, .Vulkan_Device }
	qpci := vk.QueryPoolCreateInfo{sType = .QUERY_POOL_CREATE_INFO, queryType = .TIMESTAMP, queryCount = 8}
	if vk.CreateQueryPool(ctx.device, &qpci, nil, &ctx.query_pool) != .SUCCESS { return ctx, .Vulkan_Device }
	pcci := vk.PipelineCacheCreateInfo{sType = .PIPELINE_CACHE_CREATE_INFO}
	if vk.CreatePipelineCache(ctx.device, &pcci, nil, &ctx.pipe_cache) != .SUCCESS { return ctx, .Vulkan_Pipeline }

	// Shared 3-storage-buffer descriptor layout + 32B push constants
	bindings := [3]vk.DescriptorSetLayoutBinding{
		{binding = 0, descriptorType = .STORAGE_BUFFER, descriptorCount = 1, stageFlags = {.COMPUTE}},
		{binding = 1, descriptorType = .STORAGE_BUFFER, descriptorCount = 1, stageFlags = {.COMPUTE}},
		{binding = 2, descriptorType = .STORAGE_BUFFER, descriptorCount = 1, stageFlags = {.COMPUTE}},
	}
	dslci := vk.DescriptorSetLayoutCreateInfo{sType = .DESCRIPTOR_SET_LAYOUT_CREATE_INFO, bindingCount = 3, pBindings = &bindings[0]}
	if vk.CreateDescriptorSetLayout(ctx.device, &dslci, nil, &ctx.desc_layout) != .SUCCESS { return ctx, .Vulkan_Pipeline }
	pcr := vk.PushConstantRange{stageFlags = {.COMPUTE}, offset = 0, size = u32(size_of(Push_Params))}
	plci := vk.PipelineLayoutCreateInfo{sType = .PIPELINE_LAYOUT_CREATE_INFO, setLayoutCount = 1, pSetLayouts = &ctx.desc_layout, pushConstantRangeCount = 1, pPushConstantRanges = &pcr}
	if vk.CreatePipelineLayout(ctx.device, &plci, nil, &ctx.pipe_layout) != .SUCCESS { return ctx, .Vulkan_Pipeline }
	psize := vk.DescriptorPoolSize{type = .STORAGE_BUFFER, descriptorCount = 3}
	dpci := vk.DescriptorPoolCreateInfo{sType = .DESCRIPTOR_POOL_CREATE_INFO, maxSets = 1, poolSizeCount = 1, pPoolSizes = &psize}
	if vk.CreateDescriptorPool(ctx.device, &dpci, nil, &ctx.desc_pool) != .SUCCESS { return ctx, .Vulkan_Pipeline }
	dsai := vk.DescriptorSetAllocateInfo{sType = .DESCRIPTOR_SET_ALLOCATE_INFO, descriptorPool = ctx.desc_pool, descriptorSetCount = 1, pSetLayouts = &ctx.desc_layout}
	if vk.AllocateDescriptorSets(ctx.device, &dsai, &ctx.desc_set) != .SUCCESS { return ctx, .Vulkan_Pipeline }
	return ctx, .None
}

heph_vk_destroy :: proc(ctx: ^Heph_Vk_Ctx) {
	if ctx == nil { return }
	if ctx.device != nil {
		_ = vk.DeviceWaitIdle(ctx.device)
		if ctx.desc_pool != 0   { vk.DestroyDescriptorPool(ctx.device, ctx.desc_pool, nil) }
		if ctx.pipe_layout != 0 { vk.DestroyPipelineLayout(ctx.device, ctx.pipe_layout, nil) }
		if ctx.desc_layout != 0 { vk.DestroyDescriptorSetLayout(ctx.device, ctx.desc_layout, nil) }
		if ctx.pipe_cache != 0  { vk.DestroyPipelineCache(ctx.device, ctx.pipe_cache, nil) }
		if ctx.query_pool != 0  { vk.DestroyQueryPool(ctx.device, ctx.query_pool, nil) }
		if ctx.fence != 0       { vk.DestroyFence(ctx.device, ctx.fence, nil) }
		if ctx.cmd_pool != 0    { vk.DestroyCommandPool(ctx.device, ctx.cmd_pool, nil) }
		vk.DestroyDevice(ctx.device, nil)
	}
	if ctx.debug_messenger != 0 { vk.DestroyDebugUtilsMessengerEXT(ctx.instance, ctx.debug_messenger, nil) }
	if ctx.instance != nil      { vk.DestroyInstance(ctx.instance, nil) }
	if ctx.lib != nil           { dynlib.unload_library(ctx.lib) }
	free(ctx)
}

heph_buf_create :: proc(ctx: ^Heph_Vk_Ctx, size: u64, device_local: bool) -> (buf: Heph_Buffer, err: Heph_Error) {
	if size == 0 { return {}, .Invalid_Input }
	if device_local && (ctx.live_device_b + size > ctx.device_budget_b) { return {}, .Budget_Exceeded }
	bci := vk.BufferCreateInfo{
		sType = .BUFFER_CREATE_INFO, size = vk.DeviceSize(size),
		usage = {.STORAGE_BUFFER, .TRANSFER_SRC, .TRANSFER_DST},
		sharingMode = .EXCLUSIVE,
	}
	if vk.CreateBuffer(ctx.device, &bci, nil, &buf.handle) != .SUCCESS { return {}, .Vulkan_Alloc }
	req: vk.MemoryRequirements
	vk.GetBufferMemoryRequirements(ctx.device, buf.handle, &req)
	flags: vk.MemoryPropertyFlags = {.DEVICE_LOCAL} if device_local else {.HOST_VISIBLE, .HOST_COHERENT}
	mt: u32; found: bool
	if !device_local {
		// Prefer HOST_CACHED for fast CPU readback (prevents uncached WC stalls on NVIDIA PCIe!)
		mt, found = find_mem_type(&ctx.mem_props, req.memoryTypeBits, {.HOST_VISIBLE, .HOST_COHERENT, .HOST_CACHED})
		if !found { mt, found = find_mem_type(&ctx.mem_props, req.memoryTypeBits, flags) }
	} else {
		mt, found = find_mem_type(&ctx.mem_props, req.memoryTypeBits, flags)
	}
	if !found { vk.DestroyBuffer(ctx.device, buf.handle, nil); return {}, .Vulkan_Alloc }
	mai := vk.MemoryAllocateInfo{sType = .MEMORY_ALLOCATE_INFO, allocationSize = req.size, memoryTypeIndex = mt}
	if vk.AllocateMemory(ctx.device, &mai, nil, &buf.memory) != .SUCCESS { vk.DestroyBuffer(ctx.device, buf.handle, nil); return {}, .Vulkan_Alloc }
	if vk.BindBufferMemory(ctx.device, buf.handle, buf.memory, 0) != .SUCCESS {
		vk.FreeMemory(ctx.device, buf.memory, nil); vk.DestroyBuffer(ctx.device, buf.handle, nil); return {}, .Vulkan_Alloc
	}
	if !device_local {
		mp: rawptr
		if vk.MapMemory(ctx.device, buf.memory, 0, vk.DeviceSize(size), {}, &mp) != .SUCCESS {
			vk.FreeMemory(ctx.device, buf.memory, nil); vk.DestroyBuffer(ctx.device, buf.handle, nil); return {}, .Vulkan_Alloc
		}
		buf.mapped = cast([^]u8)mp
		ctx.live_host_b += size
		if ctx.live_host_b > ctx.peak_host_b { ctx.peak_host_b = ctx.live_host_b }
	} else {
		ctx.live_device_b += size
		if ctx.live_device_b > ctx.peak_device_b { ctx.peak_device_b = ctx.live_device_b }
	}
	buf.size = size; buf.is_device = device_local
	ctx.alloc_count += 1
	return buf, .None
}

heph_buf_destroy :: proc(ctx: ^Heph_Vk_Ctx, buf: ^Heph_Buffer) {
	if buf.handle == 0 { return }
	if buf.mapped != nil { vk.UnmapMemory(ctx.device, buf.memory); buf.mapped = nil }
	vk.DestroyBuffer(ctx.device, buf.handle, nil)
	vk.FreeMemory(ctx.device, buf.memory, nil)
	if buf.is_device { ctx.live_device_b -= buf.size } else { ctx.live_host_b -= buf.size }
	ctx.free_count += 1
	buf^ = {}
}

heph_pipe_load :: proc(ctx: ^Heph_Vk_Ctx, spv_path: string) -> (p: Heph_Pipeline, err: Heph_Error) {
	data, rerr := os.read_entire_file(spv_path, context.allocator)
	if rerr != nil || len(data) == 0 || (len(data) & 3) != 0 { return {}, .Vulkan_Shader }
	defer delete(data)
	smci := vk.ShaderModuleCreateInfo{sType = .SHADER_MODULE_CREATE_INFO, codeSize = len(data), pCode = cast([^]u32)raw_data(data)}
	if vk.CreateShaderModule(ctx.device, &smci, nil, &p.module) != .SUCCESS { return {}, .Vulkan_Shader }
	cpci := vk.ComputePipelineCreateInfo{
		sType = .COMPUTE_PIPELINE_CREATE_INFO,
		stage = vk.PipelineShaderStageCreateInfo{sType = .PIPELINE_SHADER_STAGE_CREATE_INFO, stage = {.COMPUTE}, module = p.module, pName = "main"},
		layout = ctx.pipe_layout,
	}
	if vk.CreateComputePipelines(ctx.device, ctx.pipe_cache, 1, &cpci, nil, &p.pipe) != .SUCCESS {
		vk.DestroyShaderModule(ctx.device, p.module, nil); return {}, .Vulkan_Pipeline
	}
	return p, .None
}

heph_pipe_destroy :: proc(ctx: ^Heph_Vk_Ctx, p: ^Heph_Pipeline) {
	if p.pipe != 0   { vk.DestroyPipeline(ctx.device, p.pipe, nil) }
	if p.module != 0 { vk.DestroyShaderModule(ctx.device, p.module, nil) }
	p^ = {}
}

heph_copy_buf :: proc(ctx: ^Heph_Vk_Ctx, src, dst: ^Heph_Buffer, size: u64) -> Heph_Error {
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	reg := vk.BufferCopy{size = vk.DeviceSize(size)}
	vk.CmdCopyBuffer(ctx.cmd_buf, src.handle, dst.handle, 1, &reg)
	_ = vk.EndCommandBuffer(ctx.cmd_buf)
	_ = vk.ResetFences(ctx.device, 1, &ctx.fence)
	si := vk.SubmitInfo{sType = .SUBMIT_INFO, commandBufferCount = 1, pCommandBuffers = &ctx.cmd_buf}
	res := vk.QueueSubmit(ctx.queue, 1, &si, ctx.fence)
	if res == .ERROR_DEVICE_LOST { ctx.device_lost = true; return .Device_Lost }
	if res != .SUCCESS { return .Vulkan_Submit }
	wres := vk.WaitForFences(ctx.device, 1, &ctx.fence, true, max(u64))
	if wres == .ERROR_DEVICE_LOST { ctx.device_lost = true; return .Device_Lost }
	return .None if wres == .SUCCESS else .Vulkan_Submit
}

heph_bind_3buf :: proc(ctx: ^Heph_Vk_Ctx, b0, b1, b2: ^Heph_Buffer) {
	infos := [3]vk.DescriptorBufferInfo{
		{buffer = b0.handle, offset = 0, range = vk.DeviceSize(b0.size)},
		{buffer = b1.handle, offset = 0, range = vk.DeviceSize(b1.size)},
		{buffer = b2.handle, offset = 0, range = vk.DeviceSize(b2.size)},
	}
	writes := [3]vk.WriteDescriptorSet{
		{sType = .WRITE_DESCRIPTOR_SET, dstSet = ctx.desc_set, dstBinding = 0, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &infos[0]},
		{sType = .WRITE_DESCRIPTOR_SET, dstSet = ctx.desc_set, dstBinding = 1, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &infos[1]},
		{sType = .WRITE_DESCRIPTOR_SET, dstSet = ctx.desc_set, dstBinding = 2, descriptorCount = 1, descriptorType = .STORAGE_BUFFER, pBufferInfo = &infos[2]},
	}
	vk.UpdateDescriptorSets(ctx.device, 3, &writes[0], 0, nil)
}

heph_dispatch_timed :: proc(ctx: ^Heph_Vk_Ctx, p: ^Heph_Pipeline, b0, b1, b2: ^Heph_Buffer, pc: Push_Params, groups_x: u32) -> (gpu_ms: f64, err: Heph_Error) {
	heph_bind_3buf(ctx, b0, b1, b2)
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	vk.CmdResetQueryPool(ctx.cmd_buf, ctx.query_pool, 0, 2)
	vk.CmdWriteTimestamp(ctx.cmd_buf, {.TOP_OF_PIPE}, ctx.query_pool, 0)
	vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, p.pipe)
	vk.CmdBindDescriptorSets(ctx.cmd_buf, .COMPUTE, ctx.pipe_layout, 0, 1, &ctx.desc_set, 0, nil)
	pc_v := pc
	vk.CmdPushConstants(ctx.cmd_buf, ctx.pipe_layout, {.COMPUTE}, 0, u32(size_of(Push_Params)), &pc_v)
	vk.CmdDispatch(ctx.cmd_buf, groups_x, 1, 1)
	mb := vk.MemoryBarrier2{
		sType = .MEMORY_BARRIER_2,
		srcStageMask = {.COMPUTE_SHADER}, srcAccessMask = {.SHADER_WRITE},
		dstStageMask = {.COMPUTE_SHADER, .TRANSFER}, dstAccessMask = {.SHADER_READ, .TRANSFER_READ},
	}
	dep := vk.DependencyInfo{sType = .DEPENDENCY_INFO, memoryBarrierCount = 1, pMemoryBarriers = &mb}
	vk.CmdPipelineBarrier2(ctx.cmd_buf, &dep)
	vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 1)
	_ = vk.EndCommandBuffer(ctx.cmd_buf)

	_ = vk.ResetFences(ctx.device, 1, &ctx.fence)
	si := vk.SubmitInfo{sType = .SUBMIT_INFO, commandBufferCount = 1, pCommandBuffers = &ctx.cmd_buf}
	res := vk.QueueSubmit(ctx.queue, 1, &si, ctx.fence)
	if res == .ERROR_DEVICE_LOST { ctx.device_lost = true; return 0, .Device_Lost }
	if res != .SUCCESS { return 0, .Vulkan_Submit }
	if vk.WaitForFences(ctx.device, 1, &ctx.fence, true, max(u64)) != .SUCCESS { return 0, .Vulkan_Submit }
	ctx.dispatch_count += 1
	ts: [2]u64
	if ctx.caps.timestamps_supported && vk.GetQueryPoolResults(ctx.device, ctx.query_pool, 0, 2, size_of(ts), &ts[0], size_of(u64), {._64, .WAIT}) == .SUCCESS {
		dt := f64(ts[1] - ts[0]) * f64(ctx.caps.timestamp_period_ns)
		gpu_ms = dt / 1_000_000.0
	}
	return gpu_ms, .None
}

// Execute a chain of 3 separate compute stages with Synchronization2 barriers inside ONE command buffer (for H07 comparison!)
heph_dispatch_3stage_timed :: proc(ctx: ^Heph_Vk_Ctx, p0, p1, p2: ^Heph_Pipeline, b0, b1, b2: ^Heph_Buffer, pc: Push_Params, groups_x: u32) -> (gpu_ms: f64, err: Heph_Error) {
	heph_bind_3buf(ctx, b0, b1, b2)
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	vk.CmdResetQueryPool(ctx.cmd_buf, ctx.query_pool, 0, 2)
	vk.CmdWriteTimestamp(ctx.cmd_buf, {.TOP_OF_PIPE}, ctx.query_pool, 0)
	pc_v := pc
	mb := vk.MemoryBarrier2{
		sType = .MEMORY_BARRIER_2,
		srcStageMask = {.COMPUTE_SHADER}, srcAccessMask = {.SHADER_WRITE},
		dstStageMask = {.COMPUTE_SHADER}, dstAccessMask = {.SHADER_READ, .SHADER_WRITE},
	}
	dep := vk.DependencyInfo{sType = .DEPENDENCY_INFO, memoryBarrierCount = 1, pMemoryBarriers = &mb}
	pipes := [3]^Heph_Pipeline{p0, p1, p2}
	for i := 0; i < 3; i += 1 {
		vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, pipes[i].pipe)
		vk.CmdBindDescriptorSets(ctx.cmd_buf, .COMPUTE, ctx.pipe_layout, 0, 1, &ctx.desc_set, 0, nil)
		vk.CmdPushConstants(ctx.cmd_buf, ctx.pipe_layout, {.COMPUTE}, 0, u32(size_of(Push_Params)), &pc_v)
		vk.CmdDispatch(ctx.cmd_buf, groups_x, 1, 1)
		if i < 2 { vk.CmdPipelineBarrier2(ctx.cmd_buf, &dep) }
	}
	vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 1)
	_ = vk.EndCommandBuffer(ctx.cmd_buf)
	_ = vk.ResetFences(ctx.device, 1, &ctx.fence)
	si := vk.SubmitInfo{sType = .SUBMIT_INFO, commandBufferCount = 1, pCommandBuffers = &ctx.cmd_buf}
	if vk.QueueSubmit(ctx.queue, 1, &si, ctx.fence) != .SUCCESS { return 0, .Vulkan_Submit }
	if vk.WaitForFences(ctx.device, 1, &ctx.fence, true, max(u64)) != .SUCCESS { return 0, .Vulkan_Submit }
	ctx.dispatch_count += 3
	ts: [2]u64
	if ctx.caps.timestamps_supported && vk.GetQueryPoolResults(ctx.device, ctx.query_pool, 0, 2, size_of(ts), &ts[0], size_of(u64), {._64, .WAIT}) == .SUCCESS {
		gpu_ms = f64(ts[1] - ts[0]) * f64(ctx.caps.timestamp_period_ns) / 1_000_000.0
	}
	return gpu_ms, .None
}
