package graph_render_v2_gen100m

import "core:fmt"
import gr "../src"

NODE_COUNT :: u64(100_000_000)
EDGE_COUNT :: u64(100_000_000)
CROSS_EDGE_COUNT :: u64(500_000)
OUTPUT_PATH :: "C:/orraenix-data/graph-v2-lab/synth-100m.phxg2"

main :: proc() {
	err := gr.generate_phxg2_streamed(OUTPUT_PATH, NODE_COUNT, EDGE_COUNT, CROSS_EDGE_COUNT)
	if err != .None {
		fmt.println("PHXG2 generation failed:", err)
		return
	}
	brick_count := (NODE_COUNT + gr.NODES_PER_BRICK - 1) / gr.NODES_PER_BRICK
	fmt.printf("generated %s: %d nodes, %d edges, %d bricks\n", OUTPUT_PATH, NODE_COUNT, EDGE_COUNT, brick_count)
}
