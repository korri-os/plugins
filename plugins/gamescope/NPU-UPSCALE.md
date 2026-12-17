# NPU upscaling and frame interpolation: measured, not built

Decision (2026-12-17): Gamescope keeps FSR1 and NIS on the GPU. No NPU
filter is built. On the Nubia RedMagic 11 Pro (NX809J, SM8850, Adreno 840,
Hexagon v81 HTP), no openly licensed super-resolution model beat FSR1 within
the frame budget at an acceptable temperature. This file records the
measurements so that a later attempt starts from them.

## Path that was measured

The path has no copies and loads every proprietary part at run time
(`dlopen`):

1. A compute pass reads the game's layer-0 texture and writes a linear NHWC
   uint8 RGBA tensor into a storage buffer.
2. The buffer is a dma-buf that the QNN HTP backend allocated (ONNX Runtime's
   shared allocator for the QNN EP, `OrtDeviceMemoryType_HOST_ACCESSIBLE`).
   `rpcmem_to_fd` (libcdsprpc) returns its fd at offset 0. Vulkan imports
   the fd (`VK_EXT_external_memory_dma_buf`). The output tensor works the
   same way.
3. ONNX Runtime's C API (MIT) runs the model on the HTP through the QNN EP
   plugin (`RegisterExecutionProviderLibrary` with the name
   `QNNExecutionProvider`; the device's EP name is the registration name).
   The prototype waits for a fence before the run and for the run before the
   next pass. A real filter would export a sync_file instead.
4. A compute pass reads the output tensor into the image that the composite
   samples (RCAS or blit).

ONNX Runtime compiles the model for v81 on the phone (`libQnnHtpPrepare`,
0.8 to 2.8 s) and saves an EP-context model (`ep.context_enable`). A
session from that saved context took 77 to 88 ms. No unfree file is built
or shipped. The other paths were not needed for the measurement: npud has
no generic model operation (protocol v2), and a direct QNN client needs the
proprietary QNN headers.

## Models

QuickSRNet Small, Medium and Large, 2x, from the AIMET model zoo
(<https://github.com/quic/aimet-model-zoo>, release
`phase_2_january_artifacts`, `quicksrnet_{small,medium,large}_2x_checkpoint_float32.pth.tar`).
The repository's licence is BSD-3-Clause (GitHub licence API:
`LICENSE.md`, `BSD-3-Clause`). Qualcomm AI Hub loads the same checkpoints for
its QuickSRNet models and labels them BSD-3-Clause. The models were exported
to ONNX with NHWC RGBA uint8 input and output (the alpha input has zero
weights) and quantised to QDQ uint8 with ONNX Runtime. Calibration used two
Sintel frames.

## Results

Test frames: three Sintel frames (CC BY 3.0) and three game screenshots from
Wikimedia Commons (0 A.D. twice, Xonotic). Each frame is a centre crop at the
output size (ground truth); a 2x box-filter downscale of it is the input. GPU
times are Vulkan timestamps (median of 50 to 60 runs) of Gamescope 3.16.31's
own `cs_easu_fp16` and `cs_nis_fp16` shaders and an RCAS pass from
`ffx_fsr1.h`, in a standalone program on asama as user `korri`. The HTP
time is the wall time of `RunWithBinding`.

### Time per frame

| Output | FSR1 GPU (EASU + RCAS) | NIS GPU | NPU path, Small | NPU path, Medium | NPU path, Large |
| --- | --- | --- | --- | --- | --- |
| 1216x2688 (panel, 608x1344 in) | 1.32 to 1.68 ms | 2.4 to 3.6 ms | GPU 0.8 to 1.5 ms + HTP 1.5 to 2.2 ms; 2.7 to 4.1 ms in series | GPU 1.0 to 2.1 ms + HTP 1.9 to 2.5 ms; 3.2 to 5.1 ms | GPU 2.1 ms + HTP 7.8 to 8.0 ms; 10.3 to 10.5 ms |
| 2880x1800 (dock, 1440x900 in) | 2.62 to 2.93 ms | 4.3 to 6.2 ms | GPU 1.5 to 1.8 ms + HTP 2.6 to 3.6 ms; 4.5 to 5.8 ms | GPU 1.8 to 3.3 ms + HTP 3.4 to 3.7 ms; 5.6 to 7.3 ms | GPU 3.3 ms + HTP 14.5 to 15.5 ms; 18.2 to 19.2 ms |

The NPU path's GPU time is the two conversion passes (NHWC pack and unpack).
It is not lower than FSR1's GPU time. With the unpack fused into the
composite it would be lower by about one pass (not built). The HTP runs in
parallel with the GPU: with the NPU looping, an 8-pass GPU load took 8.11 ms
against 7.80 ms alone (+4%). The HTP run took 1.46 ms against 1.42 ms (+3%).

### Quality (mean over the frames)

| Output | Bilinear | EASU only | FSR1 | NIS | Small int8 | Medium int8 | Large int8 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1216x2688, PSNR / SSIM (n=6) | 35.91 / 0.880 | 37.51 / 0.898 | 35.63 / 0.905 | 31.19 / 0.887 | 22.83 / 0.733 | 24.25 / 0.875 | 35.85 / 0.911 |
| 2880x1800, PSNR / SSIM (n=3) | 26.34 / 0.781 | 26.83 / 0.811 | 26.74 / 0.829 | 23.41 / 0.801 | 22.53 / 0.740 | 23.29 / 0.810 | 26.41 / 0.840 |

Small and Medium lose about 3 dB in uint8 (colour shift and a pixel grid).
Even in float32 on the CPU they are no better than bicubic: on one 0 A.D.
frame, bicubic 23.95 dB, Small f32 24.00 dB, Medium f32 24.00 dB, Large f32
23.83 dB. 16-bit activations brought Medium to 23.75 dB on the CPU, but the
HTP refused that graph (`conv_last`, QNN error 3110). Large is close to FSR1:
SSIM +0.007, PSNR +0.2 dB, and slightly softer to the eye.

### Heat (60 s at 60 Hz, panel size, paced loop)

| Load | NPU zone (nsphmx) max | GPU zone max | Late frames |
| --- | --- | --- | --- |
| FSR1 on the GPU | 48.8 °C (NPU idle) | 50.5 °C | 2 of 3600 |
| Small, burst | 60.5 °C | 54.4 °C | 0 of 3600 |
| Small, sustained high performance | 58.9 °C | 53.6 °C | 0 of 3600 |
| Large, sustained high performance | 105.1 °C | 67.5 °C | 3 of 3600 |

Battery power was not measured: the phone was charging during the runs, so
`current_now` showed the charger, not the load.

## Why it stopped

- Small and Medium fit the budget and stay cool, but their output is worse
  than bilinear, and their float32 ceiling is bicubic.
- Large is the only model that matches FSR1. It adds about 9 ms of latency
  at the panel size and about 16 ms at the dock size, takes the NPU hotspots
  above 100 °C within a minute, and cannot run at 120 Hz.
- The NPU path does not save GPU time unless the conversion passes are fused
  into the composite.

A later attempt needs a model trained for game frames, which preserves
sharp edges and text, at QuickSRNet Small's cost (about 1.5 ms on the HTP
for 608x1344). It also needs quantisation-aware weights (AIMET's int8
encodings for QuickSRNet are a start) and a battery power measurement on
battery.

## Frame interpolation, 30 to 60 fps (2026-12-17)

Result: interpolation fits the budget when the flow runs at half the game's
resolution. It passed the stop rule; nothing is built yet.

### Model and weights

RIFE 4.22-lite from Practical-RIFE (<https://github.com/hzwer/Practical-RIFE>,
MIT). Its README says the linked weights are under the same MIT licence. The
author hosts them on Google Drive. HolyWu/vs-rife (MIT) mirrors them as a
GitHub release asset at a stable URL:
`https://github.com/HolyWu/vs-rife/releases/download/model/flownet_v4.22.lite.pkl`
(21429303 bytes, sha256
`8f6fb9105ba9e946762ee7190acbca3ca1cf14193eb81ca0955d492fb8558692`). Nobody
compared the mirror with the Drive file. IFRNet (Dropbox) and FILM (Google
Drive, and a much larger model) were not measured.

The weights were measured only. They are in no repository, store path or
cache.

### Paths

- ONNX Runtime QNN EP: the exported graph (with `GridSample`, fp16)
  compiled, but the HTP refused to load it: `Failed to prepare graph 256.
  Error 6020 through transport layer`, then `QNN_GRAPH_ERROR_INVALID_HANDLE`
  on every run, at 608x1344 and at 960x544. QNN expanded the graph to about
  85000 operations.
- npud `INIT_FG` works. npud builds its own int8 graph from a DFG422Q1
  bundle. `denialwm/denial-gaming` `upscaler/tools/export_rife422.py`
  (commit `0e53d3e9`) made the bundle from the mirrored weights. A Sintel
  4K frame (CC BY 3.0) replaced the tool's AION 2 calibration frame. The
  tool reported 48.46 dB (W8A8, flow16) against 49.97 dB (FP32) at 832x576.
  npud reads `/var/lib/npud/fg_rife422_qnn.bin` at every `INIT_FG`, so it
  needs no restart. npud returns flow and mask at the input size; the client
  warps on the GPU. npud refuses a side above 1024 pixels, so 608x1344 runs
  as flow at 320x672.

### Measurements (asama, as user `korri`, npud doorbell)

| Flow size (game frame) | `graphExecute` median | Round trip in a 30 Hz loop (median / p99) | Hottest NPU zone, 60 s at 30 Hz | Compile on first use |
| --- | --- | --- | --- | --- |
| 320x672 (608x1344) | 4.54 ms (4.95 to 5.83 ms on real frames) | 6.18 / 10.72 ms | 45 to 53 °C | 6.6 s |
| 480x288 (960x540) | 2.66 ms | 3.83 / 8.35 ms | 46 to 53 °C | 3.6 s |
| 960x544 (960x540, flow at full size) | 23.61 ms | 23.02 / 30.58 ms | 45 to 72 °C | 16.7 s |
| 576x1024 | 32.34 ms | not run | not run | 23.3 s |

No run in the loops was late at 30 Hz. The round trip includes waking npud's
doorbell thread, which sleeps between frames. Full-size flow misses the
16.7 ms slot.

Added latency: the interpolated frame between frames n and n+1 can only be
made after frame n+1 arrives, and frame n+1 then shows one 60 Hz slot
later. Frame n+1 arrives on screen 16.7 ms plus the compute time later than
at plain 30 fps: about 23 ms at 608x1344 and about 20.5 ms at 540p (6.2 and
3.8 ms loop medians). The GPU downscale and warp passes were not built. A
bilinear pass at 1216x2688 took 0.32 ms, so they should add well under
1 ms (inferred).

Quality: Sintel triplets n, n+1, n+2 (24 fps, so twice the motion of 30 to
60 fps). The interpolated frame from n and n+2 is compared with the real n+1.
The flow ran in npud, and a numpy copy of the GPU warp produced the frame.

| Frames | 30 fps (repeat n) | Blend | RIFE via npud, 608x1344 (flow 320x672) | RIFE via npud, 960x540 (flow 480x288) |
| --- | --- | --- | --- | --- |
| 2000 | 29.45 dB | 32.28 dB | 38.24 dB | 36.94 dB |
| 6000 | 18.90 dB | 20.96 dB | 27.40 dB | 27.44 dB |
| 10000 | 22.44 dB | 25.17 dB | 32.81 dB | 32.69 dB |
| 13000 | 20.41 dB | 22.36 dB | 25.24 dB | 24.14 dB |

Battery power was not measured: the phone was charging.

### What building it needs

- A Gamescope client of npud's `INIT_FG` and doorbell. It would downscale
  the two frames into npud's input dma-buf, warp at full size from the flow
  and mask, and present the result between frames n and n+1 on a 60 Hz
  timeline. It would fall back to plain presentation when npud or the
  weights are missing, or when a run misses its slot.
- A reproducible weights bundle for npud: a Nix derivation could fetch the
  mirrored weights by hash and the Sintel frame, and run
  `export_rife422.py`. This belongs to nixos-nx809j, where npud is packaged.
- No change in npud is needed for 30 to 60 fps at these sizes.

## Frame interpolation built (patch 0010, 2026-12-17)

Patch `0010` adds `--npu-interpolate` (`video.npu-interpolate`, off by
default). README.md describes how it engages, falls back and logs. This
section records the device run.

Setup: asama as user `korri`. Ghostship (Super Mario 64) runs with
`InterpolationFPS` 30 in a private config copy, under Gamescope `-w 608 -h
1344 -W 1216 -H 2688 -r 60`, nested in a private headless Sway 1.12. The
flow runs at 320x672 in npud, with the weights at
`/var/lib/npud/fg_rife422_qnn.bin` (made as above, removed after the run).

| | Plain | `--npu-interpolate` |
| --- | --- | --- |
| Interpolated frames per 10 s | 0 | 300 of 300 game frames (first 7 minutes) |
| Paints per 10 s | 300 | 555 to 581 |
| Paint gap p50 / p95 / p99 | 33.3 ms | 16.1 to 16.6 / 32.0 / 32.2 to 33.4 ms |
| Real frame shown later than without | 0 | 16.6 to 16.8 ms |
| Paint wait for the flow (the middle frame) | 0 | 2.5 to 3.8 ms (trace) |
| NPU time (doorbell round trip) | 0 | 3.0 to 3.1 ms average, max 10.5 to 12.7 ms |
| Worker wait for the GPU pack | 0 | 0.31 to 0.36 ms average (copy and warp GPU time not measured) |
| Misses in 7 minutes | 0 | 4 |
| Hottest NPU zone, 10 minutes | 44 to 46 °C | 62 °C |

About 9% of the paint gaps while engaged are longer than 1.5 vblanks (48 to
54 per 10 s), so some frames still stay on screen for two vblanks. The cause
is not found yet. After 7 minutes Simon started Hades through Korri on the
same phone. Ghostship then ran at 38 to 46 ms per frame (its own log), and
Gamescope disengaged as designed (passthrough 70 to 709). The numbers above
are from the 7 minutes before that.

Not measured yet: a run nested in the Korri compositor on the panel, a
capture, and battery power (the phone was charging). A game that Korri
launches runs in `korri-nested-sandbox`. Its Landlock scope blocks npud's
abstract socket (`EPERM`, verified with a PING as `korri` inside and outside
the sandbox). npud must also listen on `/run/npud/socket` before the
setting works in a Korri launch.
