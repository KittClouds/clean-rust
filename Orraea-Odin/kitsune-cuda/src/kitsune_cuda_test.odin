package kitsune_cuda

import "core:fmt"
import "core:testing"

@(test)
test_kitsune_cuda_driver_alloc_and_pinned :: proc(t: ^testing.T) {
	d: Driver_Ctx
	if !testing.expect(t, driver_init(&d), "driver_init without PTX must succeed on NVIDIA GPU") do return
	defer driver_destroy(&d)

	testing.expect(t, len(d.device_name) > 0, "device_name populated")

	track: u64 = 0
	dev_buf, ok_dev := dev_alloc_track(&d, 4096, &track)
	testing.expect(t, ok_dev && track == 4096, "dev_alloc_track 4096 B")
	defer cu_free(&d, &dev_buf)

	host_p, ok_pin := pinned_alloc(&d, 4096)
	testing.expect(t, ok_pin && host_p != nil, "pinned_alloc 4096 B")
	defer pinned_free(&d, &host_p)

	src := ([^]u32)(host_p)[:1024]
	for i in 0..<1024 do src[i] = u32(i * 7 + 3)

	rc1 := d.procs.cuMemcpyHtoDAsync_v2(dev_buf, host_p, 4096, d.stream)
	testing.expect_value(t, rc1, CUDA_SUCCESS)
	testing.expect(t, stream_sync(&d), "sync after HtoD before overwriting host staging")
	for i in 0..<1024 do src[i] = 0
	rc2 := d.procs.cuMemcpyDtoHAsync_v2(host_p, dev_buf, 4096, d.stream)
	testing.expect_value(t, rc2, CUDA_SUCCESS)
	testing.expect(t, stream_sync(&d), "stream_sync must succeed")
	testing.expect_value(t, src[511], u32(511 * 7 + 3))

	fmt.printfln("kitsune-cuda: device=%s roundtrip_4k=ok", d.device_name)
}
