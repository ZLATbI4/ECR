---
name: ecr-performance
description: Measure ECR first and repeated panel latency, scrolling, memory growth and potential leaks on macOS.
---

# ecr-performance

Record the hardware, OS, build configuration and measurement boundary. Use the same workload and build settings for comparisons. Begin with `./qa.sh panels`. Run `./qa.sh memory` for repeated opens, child panels and teardown. Use `./qa.sh benchmark` to measure optimized history storage and 60 module actions per run. Compare direct dispatch with explicit pre-layout, accounting for preparation time. Review warm footprint samples and the leaks result separately. The idle interval allows cancellation and deallocation.

Use [TC-0011](../../../QA/TestCases/performance/TC-0011.md) as an investigation threshold. Compare dispatch to displayIfNeeded separately from physical pointer to visible frame. Use Time Profiler for main-thread stalls. For rising memory, compare steady-state batches after warmup, inspect allocations and check event monitors, tasks, observers and hosting views. An empty leaks scan cannot exclude reachable retained objects or long-term growth.

Keep raw traces in .build. Compare AppIntents startup stacks against the same PID and flag additional leak roots or growth. Record first, repeat range, sample count and scan limitations locally. Summarize verified behavior and unresolved risks in the numbered case.
