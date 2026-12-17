# NPU upscaling: measured, not built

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
