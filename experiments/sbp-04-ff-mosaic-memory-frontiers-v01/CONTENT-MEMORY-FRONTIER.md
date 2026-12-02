# Content-Memory All-In Persistent Frontier (`Stage A`)

All-in persistent budgets `B in {1024, 2048, 4096, 8192, 16384}` bytes **including** shared quantized codebook (`400 B` for `K=20`, `560 B` for `K=28`), address vectors, identity tables, and indexing (`5` EVAL seeds x `24` = `120` paired episodes per cell). Arms exceeding `B` are explicitly marked `INFEAS`. Peak working memory (`persistent + temp_solver`) is logged separately.

| Workload | Budget `B` | Mechanism | Cat Acc (`or INFEAS`) | Cont Recon Err | Persistent Bytes | Peak Working Bytes |
|---|---:|---|---:|---:|---:|---:|
| W1_uniform | 1024 B | A1_sparse_LRU | 0.2000 | 0.8011 | 976 B | 992 B |
| W1_uniform | 1024 B | A2_sparse_LFU | 0.2000 | 0.8016 | 976 B | 992 B |
| W1_uniform | 1024 B | A3_dense_delta_fp32 | INFEAS (1424 B) | 1.4140 | 1424 B | 1680 B |
| W1_uniform | 1024 B | A4_dense_int8_lowrank | 0.3517 | 1.0135 | 800 B | 1056 B |
| W1_uniform | 1024 B | A5_dense_dual_solver | INFEAS (2704 B) | 1.4140 | 2704 B | 6800 B |
| W1_uniform | 1024 B | A6_hybrid_25_75 | 0.2833 | 1.0525 | 944 B | 1200 B |
| W1_uniform | 1024 B | A7_hybrid_50_50 | 0.2833 | 1.0525 | 944 B | 1200 B |
| W1_uniform | 2048 B | A1_sparse_LRU | 0.5500 | 0.4520 | 1984 B | 2028 B |
| W1_uniform | 2048 B | A2_sparse_LFU | 0.5500 | 0.4525 | 1984 B | 2028 B |
| W1_uniform | 2048 B | A3_dense_delta_fp32 | 0.6229 | 0.7759 | 1424 B | 1680 B |
| W1_uniform | 2048 B | A4_dense_int8_lowrank | 0.3500 | 1.0217 | 800 B | 1056 B |
| W1_uniform | 2048 B | A5_dense_dual_solver | INFEAS (2704 B) | 1.4140 | 2704 B | 6800 B |
| W1_uniform | 2048 B | A6_hybrid_25_75 | 0.6983 | 0.6598 | 1712 B | 1968 B |
| W1_uniform | 2048 B | A7_hybrid_50_50 | 0.5771 | 0.6910 | 1632 B | 1888 B |
| W1_uniform | 4096 B | A1_sparse_LRU | 0.9958 | 0.0057 | 3280 B | 3360 B |
| W1_uniform | 4096 B | A2_sparse_LFU | 0.9958 | 0.0057 | 3280 B | 3360 B |
| W1_uniform | 4096 B | A3_dense_delta_fp32 | 0.6071 | 0.7790 | 1424 B | 1680 B |
| W1_uniform | 4096 B | A4_dense_int8_lowrank | 0.3429 | 1.0159 | 800 B | 1056 B |
| W1_uniform | 4096 B | A5_dense_dual_solver | 0.9954 | 0.4658 | 2704 B | 6800 B |
| W1_uniform | 4096 B | A6_hybrid_25_75 | 0.8337 | 0.4512 | 2288 B | 2544 B |
| W1_uniform | 4096 B | A7_hybrid_50_50 | 0.9708 | 0.1834 | 3152 B | 3408 B |
| W1_uniform | 8192 B | A1_sparse_LRU | 0.9942 | 0.0086 | 3280 B | 3360 B |
| W1_uniform | 8192 B | A2_sparse_LFU | 0.9942 | 0.0086 | 3280 B | 3360 B |
| W1_uniform | 8192 B | A3_dense_delta_fp32 | 0.6217 | 0.7787 | 1424 B | 1680 B |
| W1_uniform | 8192 B | A4_dense_int8_lowrank | 0.3354 | 1.0235 | 800 B | 1056 B |
| W1_uniform | 8192 B | A5_dense_dual_solver | 0.9958 | 0.4631 | 2704 B | 6800 B |
| W1_uniform | 8192 B | A6_hybrid_25_75 | 0.9775 | 0.1450 | 3296 B | 3552 B |
| W1_uniform | 8192 B | A7_hybrid_50_50 | 1.0000 | 0.0000 | 4304 B | 4560 B |
| W1_uniform | 16384 B | A1_sparse_LRU | 0.9958 | 0.0058 | 3280 B | 3360 B |
| W1_uniform | 16384 B | A2_sparse_LFU | 0.9958 | 0.0058 | 3280 B | 3360 B |
| W1_uniform | 16384 B | A3_dense_delta_fp32 | 0.6171 | 0.7765 | 1424 B | 1680 B |
| W1_uniform | 16384 B | A4_dense_int8_lowrank | 0.3321 | 1.0239 | 800 B | 1056 B |
| W1_uniform | 16384 B | A5_dense_dual_solver | 0.9908 | 0.4631 | 2704 B | 6800 B |
| W1_uniform | 16384 B | A6_hybrid_25_75 | 1.0000 | 0.0000 | 4304 B | 4560 B |
| W1_uniform | 16384 B | A7_hybrid_50_50 | 1.0000 | 0.0000 | 4304 B | 4560 B |
| W2_zipf_hot_k28 | 1024 B | A1_sparse_LRU | 0.4154 | 0.5851 | 992 B | 1004 B |
| W2_zipf_hot_k28 | 1024 B | A2_sparse_LFU | 0.5192 | 0.4816 | 992 B | 1004 B |
| W2_zipf_hot_k28 | 1024 B | A3_dense_delta_fp32 | INFEAS (1584 B) | 1.4140 | 1584 B | 1840 B |
| W2_zipf_hot_k28 | 1024 B | A4_dense_int8_lowrank | 0.5996 | 0.7150 | 960 B | 1216 B |
| W2_zipf_hot_k28 | 1024 B | A5_dense_dual_solver | INFEAS (3376 B) | 1.4140 | 3376 B | 7472 B |
| W2_zipf_hot_k28 | 1024 B | A6_hybrid_25_75 | 0.4763 | 0.7967 | 960 B | 1216 B |
| W2_zipf_hot_k28 | 1024 B | A7_hybrid_50_50 | 0.4763 | 0.7967 | 960 B | 1216 B |
| W2_zipf_hot_k28 | 2048 B | A1_sparse_LRU | 0.7406 | 0.2604 | 2000 B | 2040 B |
| W2_zipf_hot_k28 | 2048 B | A2_sparse_LFU | 0.7352 | 0.2659 | 2000 B | 2040 B |
| W2_zipf_hot_k28 | 2048 B | A3_dense_delta_fp32 | 0.7648 | 0.5093 | 1584 B | 1840 B |
| W2_zipf_hot_k28 | 2048 B | A4_dense_int8_lowrank | 0.6131 | 0.7101 | 960 B | 1216 B |
| W2_zipf_hot_k28 | 2048 B | A5_dense_dual_solver | INFEAS (3376 B) | 1.4140 | 3376 B | 7472 B |
| W2_zipf_hot_k28 | 2048 B | A6_hybrid_25_75 | 0.7750 | 0.4374 | 1872 B | 2128 B |
| W2_zipf_hot_k28 | 2048 B | A7_hybrid_50_50 | 0.6908 | 0.4873 | 1792 B | 2048 B |
| W2_zipf_hot_k28 | 4096 B | A1_sparse_LRU | 0.8740 | 0.1277 | 4016 B | 4112 B |
| W2_zipf_hot_k28 | 4096 B | A2_sparse_LFU | 0.8744 | 0.1281 | 4016 B | 4112 B |
| W2_zipf_hot_k28 | 4096 B | A3_dense_delta_fp32 | 0.7600 | 0.5089 | 1584 B | 1840 B |
| W2_zipf_hot_k28 | 4096 B | A4_dense_int8_lowrank | 0.6100 | 0.7036 | 960 B | 1216 B |
| W2_zipf_hot_k28 | 4096 B | A5_dense_dual_solver | 0.9242 | 0.4117 | 3376 B | 7472 B |
| W2_zipf_hot_k28 | 4096 B | A6_hybrid_25_75 | 0.7856 | 0.3567 | 2448 B | 2704 B |
| W2_zipf_hot_k28 | 4096 B | A7_hybrid_50_50 | 0.8081 | 0.2982 | 3312 B | 3568 B |
| W2_zipf_hot_k28 | 8192 B | A1_sparse_LRU | 0.9975 | 0.0037 | 4592 B | 4704 B |
| W2_zipf_hot_k28 | 8192 B | A2_sparse_LFU | 0.9975 | 0.0037 | 4592 B | 4704 B |
| W2_zipf_hot_k28 | 8192 B | A3_dense_delta_fp32 | 0.7477 | 0.5141 | 1584 B | 1840 B |
| W2_zipf_hot_k28 | 8192 B | A4_dense_int8_lowrank | 0.6140 | 0.6945 | 960 B | 1216 B |
| W2_zipf_hot_k28 | 8192 B | A5_dense_dual_solver | 0.9194 | 0.4250 | 3376 B | 7472 B |
| W2_zipf_hot_k28 | 8192 B | A6_hybrid_25_75 | 0.8015 | 0.3086 | 3456 B | 3712 B |
| W2_zipf_hot_k28 | 8192 B | A7_hybrid_50_50 | 0.8773 | 0.2077 | 5328 B | 5584 B |
| W2_zipf_hot_k28 | 16384 B | A1_sparse_LRU | 0.9965 | 0.0052 | 4592 B | 4704 B |
| W2_zipf_hot_k28 | 16384 B | A2_sparse_LFU | 0.9965 | 0.0052 | 4592 B | 4704 B |
| W2_zipf_hot_k28 | 16384 B | A3_dense_delta_fp32 | 0.7642 | 0.5103 | 1584 B | 1840 B |
| W2_zipf_hot_k28 | 16384 B | A4_dense_int8_lowrank | 0.6167 | 0.6962 | 960 B | 1216 B |
| W2_zipf_hot_k28 | 16384 B | A5_dense_dual_solver | 0.9208 | 0.4100 | 3376 B | 7472 B |
| W2_zipf_hot_k28 | 16384 B | A6_hybrid_25_75 | 0.8869 | 0.1911 | 5472 B | 5728 B |
| W2_zipf_hot_k28 | 16384 B | A7_hybrid_50_50 | 0.9012 | 0.1794 | 5616 B | 5872 B |
| W3_high_collision | 1024 B | A1_sparse_LRU | 0.2000 | 0.8005 | 976 B | 992 B |
| W3_high_collision | 1024 B | A2_sparse_LFU | 0.2000 | 0.8624 | 976 B | 992 B |
| W3_high_collision | 1024 B | A3_dense_delta_fp32 | INFEAS (1424 B) | 1.4140 | 1424 B | 1680 B |
| W3_high_collision | 1024 B | A4_dense_int8_lowrank | 0.3475 | 1.0234 | 800 B | 1056 B |
| W3_high_collision | 1024 B | A5_dense_dual_solver | INFEAS (2704 B) | 1.4140 | 2704 B | 6800 B |
| W3_high_collision | 1024 B | A6_hybrid_25_75 | 0.2879 | 1.0579 | 944 B | 1200 B |
| W3_high_collision | 1024 B | A7_hybrid_50_50 | 0.2879 | 1.0579 | 944 B | 1200 B |
| W3_high_collision | 2048 B | A1_sparse_LRU | 0.5500 | 0.4521 | 1984 B | 2028 B |
| W3_high_collision | 2048 B | A2_sparse_LFU | 0.5500 | 0.5098 | 1984 B | 2028 B |
| W3_high_collision | 2048 B | A3_dense_delta_fp32 | 0.5817 | 0.8049 | 1424 B | 1680 B |
| W3_high_collision | 2048 B | A4_dense_int8_lowrank | 0.3242 | 1.0290 | 800 B | 1056 B |
| W3_high_collision | 2048 B | A5_dense_dual_solver | INFEAS (2704 B) | 1.4140 | 2704 B | 6800 B |
| W3_high_collision | 2048 B | A6_hybrid_25_75 | 0.6571 | 0.6904 | 1712 B | 1968 B |
| W3_high_collision | 2048 B | A7_hybrid_50_50 | 0.5633 | 0.7025 | 1632 B | 1888 B |
| W3_high_collision | 4096 B | A1_sparse_LRU | 0.8475 | 0.2109 | 3280 B | 3360 B |
| W3_high_collision | 4096 B | A2_sparse_LFU | 0.8475 | 0.2109 | 3280 B | 3360 B |
| W3_high_collision | 4096 B | A3_dense_delta_fp32 | 0.5925 | 0.8017 | 1424 B | 1680 B |
| W3_high_collision | 4096 B | A4_dense_int8_lowrank | 0.3258 | 1.0308 | 800 B | 1056 B |
| W3_high_collision | 4096 B | A5_dense_dual_solver | 0.9712 | 0.4885 | 2704 B | 6800 B |
| W3_high_collision | 4096 B | A6_hybrid_25_75 | 0.7667 | 0.4915 | 2288 B | 2544 B |
| W3_high_collision | 4096 B | A7_hybrid_50_50 | 0.8438 | 0.2585 | 3152 B | 3408 B |
| W3_high_collision | 8192 B | A1_sparse_LRU | 0.8446 | 0.2156 | 3280 B | 3360 B |
| W3_high_collision | 8192 B | A2_sparse_LFU | 0.8446 | 0.2156 | 3280 B | 3360 B |
| W3_high_collision | 8192 B | A3_dense_delta_fp32 | 0.5837 | 0.8026 | 1424 B | 1680 B |
| W3_high_collision | 8192 B | A4_dense_int8_lowrank | 0.3400 | 1.0315 | 800 B | 1056 B |
| W3_high_collision | 8192 B | A5_dense_dual_solver | 0.9762 | 0.4911 | 2704 B | 6800 B |
| W3_high_collision | 8192 B | A6_hybrid_25_75 | 0.8442 | 0.2337 | 3296 B | 3552 B |
| W3_high_collision | 8192 B | A7_hybrid_50_50 | 1.0000 | 0.0000 | 4304 B | 4560 B |
| W3_high_collision | 16384 B | A1_sparse_LRU | 0.8458 | 0.2163 | 3280 B | 3360 B |
| W3_high_collision | 16384 B | A2_sparse_LFU | 0.8458 | 0.2163 | 3280 B | 3360 B |
| W3_high_collision | 16384 B | A3_dense_delta_fp32 | 0.5771 | 0.8036 | 1424 B | 1680 B |
| W3_high_collision | 16384 B | A4_dense_int8_lowrank | 0.3425 | 1.0283 | 800 B | 1056 B |
| W3_high_collision | 16384 B | A5_dense_dual_solver | 0.9792 | 0.4877 | 2704 B | 6800 B |
| W3_high_collision | 16384 B | A6_hybrid_25_75 | 1.0000 | 0.0000 | 4304 B | 4560 B |
| W3_high_collision | 16384 B | A7_hybrid_50_50 | 1.0000 | 0.0000 | 4304 B | 4560 B |
