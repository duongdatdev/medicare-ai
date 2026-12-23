# Offline skin close-up guidance

The camera and gallery use the same Dart implementation on a 96×96 sample.
A 6 → 8 → 1 MLP (65 learned parameters) scores color variation and edge
texture. The app also checks warm pixel coverage, lighting, sharpness and
framing. On supported native targets, a bundled INT8 segmentation model
provides local skin evidence through LiteRT. The tile model below is the
fallback. Neither path uploads images or downloads weights. The user can still confirm an image after a warning.

The model learns differences between two image collections. It cannot
identify lesions, diagnose disease or guarantee that an image contains skin.
Camera properties, skin tone, background and lighting can affect its output.
The checks below use image sources as proxies for content. They have no
ground truth for centering, clinical suitability or performance by skin tone.

## Reproduce the weights

Use Python 3.10, Pillow 12.3.0, NumPy 2.2.6 and PyTorch 2.14.1 CPU.
Obtain the original JPEGs listed in training.sha256 from the source datasets.
Place the ISIC identifiers in pad/ and COCO val2017 filenames in objects/
under a directory outside this repository. No source images are bundled.

- 300 [PAD-UFES-20](https://data.mendeley.com/datasets/zr7vgbcyr2/1)
  clinical close-ups from Federal University of Espírito Santo (UFES),
  ISIC collection 406, CC BY. One per patient ID.
- 300 [COCO val2017](https://cocodataset.org/dataset/detection-2017.htm)
  images without a person annotation. Individual photographs retain their
  respective licenses. The selection includes 60 food, 100 indoor, 85 animal
  and 55 vehicle images.

From the project root run the following commands.

    python tool/camera/train.py PATH_TO_TRAIN_FOLDER
    dart format lib/utils/skin_weights.g.dart
    flutter test --no-pub

The script checks file hashes. It splits each class into 240 training and
60 validation images before generating three crops per image. Standardization
uses training crops only. The logit cutoff is the 3.5th percentile on positive
validation crops with a minimum of zero. The final network accepted 173/180
positive and 3/180 negative validation crops before the other camera checks.

## Paired evaluation against 19ed2ae

Each set includes 80 PAD-UFES-20 images, 80 MILK10k clinical close-ups
(ISIC collection 425, MILK study team, CC BY-NC) and 80 COCO controls
(20 per category group). The new set was selected before training. SHA-256
and dHash (distance ≤ 6) excluded duplicates against earlier sets and between
splits. PAD patient IDs and available lesion IDs were separated. MILK10k
patient independence could not be verified. Sources overlap across sets.

| Final JPEG or preview result | Previous set before | Previous set after | New set before | New set after |
|---|---:|---:|---:|---:|
| PAD ready | 74/80 | 74/80 | 77/80 | 71/80 |
| MILK ready | 78/80 | 77/80 | 80/80 | 76/80 |
| COCO incorrectly ready | 15/80 | 0/80 | 14/80 | 3/80 |
| Skin off-center warnings | 7 | 4 | 1 | 0 |
| Skin no-subject warnings | 1 | 5 | 2 | 13 |
| BGRA vs YUV ready disagreements | 1 | 0 | 0 | 0 |
| Capture vs gallery JPEG mismatches | 0 | 0 | 0 | 0 |

On the new set, 11 previously accepted skin images received warnings and
one previous warning cleared. The three accepted controls have primary COCO
labels refrigerator, pizza and bird. The preview simulation accepted 4/80
new controls in both formats. Previews used 288×288 inputs with padded
strides and subsampled YUV420. Physical camera performance remains unverified.

All 480 artificially darkened, brightened and strongly blurred samples were
flagged in each respective test. Rotation preserved status on every sample.
Re-encoding at JPEG quality 25 changed the full status on 6/480 samples
after the change, versus 14/480 before.

## Coverage adjustment and live guidance vs 19a2365

The weights are unchanged. Inference now uses the fraction of warm pixels
inside the central 70% of the diameter as well as across the full guide.
When central coverage is high, detail at the rim has less influence.
An adjustment to the logit penalizes sparse coverage below 70% weighted
support and rewards consistent coverage above 80%. The full guide must
still meet its original 55% minimum. No tone label is supplied to the app.

Rear-camera guidance uses the dominant axis of the salience centroid in
upright display coordinates. Two consecutive matching samples are required
before showing a direction. Diagonals, missing subjects and lighting warnings
retain general guidance. Ready still requires three consecutive samples.
The centroid measures contrast and may follow shadows or clutter.

The paired runs used the same unmodified files and default centered square
on both builds. The original 480 and first SCIN set informed tuning. The
last 180 images were held out from tuning. All runs used the exported JPEG.

| Cohort | Skin ready before | Skin ready after | Controls ready before | Controls ready after |
|---|---:|---:|---:|---:|
| Previous 480 | 298/320 | 303/320 | 3/160 | 2/160 |
| SCIN development + COCO | 97/180 | 100/180 | 0/60 | 0/60 |
| SCIN held out + COCO | 54/120 | 56/120 | 2/60 | 1/60 |

[SCIN](https://github.com/google-research-datasets/scin) sampling used one
CLOSE_UP per case, first clinician rating DEFAULT_YES_IMAGE_QUALITY_SUFFICIENT
and US estimated Monk tone. The clinician rating covers the case, not
necessarily the chosen image or crop. The two new cohorts used disjoint
files, SHA-256 and dHash filtering against prior images and training data.
Each new cohort includes COCO controls without person annotations.

| Estimated tone | Development before → after | Held out before → after |
|---|---:|---:|
| 1–3 | 33 → 34 of 60 | 23 → 23 of 40 |
| 4–6 | 31 → 31 of 60 | 13 → 15 of 40 |
| 7–10 | 33 → 35 of 60 | 18 → 18 of 40 (7 only) |

The held-out sample is small and does not cover tones 8–10. Skin warnings
remain common on SCIN. The counts measure acceptance, not classification
accuracy or fairness. Users can still override warnings. The BGRA and YUV
simulations disagreed on 3/900 full statuses before and after. Re-encoding
at JPEG quality 25 changed 26/900 statuses before and 28/900 after.

## Offline skin localization vs 573c453

The same upright 96×96 luma and chroma samples feed a second 6 → 8 → 1 MLP
on a 12×12 grid. Each 8×8 tile contributes Cb/Cr means and standard deviations
of Cb, Cr, Cb + Cr and luma. The network has no position input. The largest
four-connected component needs six tiles and twice the area of the runner-up.
The result contains its center, guide coverage and coverage of the inner
four-by-four cells. Missing color samples and masked corners contribute no
evidence. Both networks run in Dart with bundled weights.

The rear camera reuses the two-sample direction stabilizer. Displaced skin
can provide a direction when the global check finds no subject. A centered
region can recover a frame with weak global texture evidence, subject to the
coverage and quality checks. Salience remains available for a spot within
a broad skin region. The model cannot identify which lesion the user intends
to photograph. No crop or automatic shutter action is triggered.

### Reproduction

    python tool/camera/train.py PATH_TO_TRAIN_FOLDER --tiles
    dart format lib/utils/tile_weights.g.dart
    flutter test --no-pub test/skin_locator_test.dart

The same training manifest and image-level split as above are used. Central
tiles inherit the source label, so supervision is approximate. The threshold
is the 95th percentile of validation control tile scores, floored at zero.
The tile model accepted 8,619/11,520 positive-source tiles and 576/11,520
control tiles. These counts do not measure segmentation accuracy.

### Paired runs on the default square crop

| Set | Skin ready before → after | Controls ready before → after |
|---|---:|---:|
| Previous 900, used during development | 459 → 476 of 620 | 3 → 3 of 280 |
| Independent 180 | 61 → 64 of 120 | 0 → 0 of 60 |

The new set contained 20 SCIN close-ups per estimated US Monk level 1–6
and 60 COCO controls. No levels 7–10 were tested in the new set. SHA-256,
filenames and dHash distance ≤ 6 were checked against the previous samples
and training pool. Skin warnings are not necessarily errors. Some controls
also changed from no subject to off-center, which can cause misleading cues.

Capture and gallery produced identical bytes and readiness for all 1,080
images on both builds. The simulated BGRA vs YUV ready disagreements rose
from 3 to 7 and full-status differences from 3 to 18. Rotations preserved
status. Strong JPEG compression changed 70 statuses vs 34 previously.
All artificial dark, bright and strong blur variants triggered warnings.
Physical-device latency, camera color calibration and live movement remain
unverified.

### Spatial checks

- 120 new SCIN center patches composited in memory on 60 new COCO
  backgrounds at five positions produced 600 controlled frames. For the 480
  displaced placements the old guide gave no direction. The new guide gave
  206 correct, 7 wrong and 267 absent direction cues on individual frames.
  One of 120 centered placements triggered a direction. These tests use
  known placement centers and do not establish real-world precision.
- On 78 [Pratheepan](https://www.cs-chan.com/downloads_skin_dataset.html)
  photos with reference masks (Tan et al., IEEE T-II, 2012), the model
  returned a dominant region on 22. For these 22, mean distance to the
  centroid of all annotated skin was 24.85% of the crop width vs 9.53%
  for the original salience centroid. All mask centroids were within the
  center tolerance, yet 12 photos prompted a direction vs zero previously.
  Group and portrait scenes are a limitation. The overall mask centroid
  can also differ from the center of one connected region. This dataset
  was used only for evaluation. No reference images are distributed.

## MobileNetV3-Small INT8 segmentation

The camera reuses an interpreter on sampled live frames. Capture and review
workers open a scoped interpreter from the same bundled bytes. Input is the
upright 96×96 guide reconstructed from luma and chroma, with neutral padding.
Output is a 24×24 sigmoid map. A 0.25 cutoff and a dominant connected component
provide the center and coverage. A centered component can recover a weak
whole-frame prediction. Exposure, blur and grid checks remain in force.
The fallback runs on missing or incompatible runtimes. An empty model mask
is a valid prediction and does not trigger fallback.

### Training

Use a separate Python 3.10 environment with tensorflow==2.15.1, Pillow and
pyarrow. Supply the 600 JPEGs above and the first
[human parsing shard](https://huggingface.co/datasets/mattmdjaga/human_parsing_dataset/blob/main/data/train-00000-of-00002-f3a663f7140ee7fd.parquet).
Run from the Flutter project root. The training script also saves a Keras file,
so use a scratch directory outside the repository.

~~~sh
python tool/camera/prepare_segmentation.py TRAIN_DIR SHARD.parquet ../tiles.npz
python tool/camera/train_segmentation.py ../tiles.npz ../skin_int8.tflite
~~~

The frozen ImageNet MobileNetV3-Small minimalistic encoder feeds three
feature maps to a decoder with a pooled RGB branch. Training used 2,480
examples and validation used 556, keeping composites with their source
images. The 3,036 examples include 600 whole-frame weak labels, 900
synthetic ellipses and 1,536 aligned body-part crops. Face, arms and legs
are proxies for skin. Quantization uses 128 training examples. All tensors
are integer. The exported 183,144-byte model achieved pooled validation
IoU 0.724 at 0.25 and 0.671 at 0.50. These proxy scores overestimate
performance on real pixel annotations.

### Paired evaluation against 92f3d7a

The previous 1,080 images were reused. The additional holdout contains 100
SCIN close-ups (one per case, 20 per US-estimated Monk level 1–5) and 60
COCO objects (20 animal, 30 indoor, 10 vehicle). Selection used seed
29122026 with filename, SHA-256 and perceptual duplicate filtering against
prior benchmark and PAD/COCO training data. No tuning used this holdout.
It provides no new evidence for levels 6–10.

| Input | Skin ready before → after | Objects ready before → after |
| --- | --- | --- |
| Previous JPEG | 540 → 578 / 740 | 3 → 4 / 340 |
| Previous BGRA | 534 → 573 / 740 | 4 → 5 / 340 |
| Previous YUV420 | 535 → 571 / 740 | 4 → 6 / 340 |
| New JPEG | 60 → 69 / 100 | 0 → 0 / 60 |
| New BGRA | 58 → 65 / 100 | 0 → 0 / 60 |
| New YUV420 | 57 → 64 / 100 | 0 → 0 / 60 |

Ready measures the full guidance decision, including quality warnings.
Every review matched the saved JPEG on both runs. All 1,240 artificial
variants per degradation triggered their respective dark, bright and blur
warnings. Full status differences increased from 0 to 88 after a 90°
rotation, 89 to 112 with JPEG quality 25, and 24 to 46 between BGRA and
YUV420. A 90° rotation flipped the binary ready decision on 26 of 1,240
frames vs zero before. Stream inputs for these comparisons are simulated.
Physical device latency remains unverified.

On the same 600 controlled placements, correct directions rose from 206
to 339 of 480 displaced cases. Wrong directions fell from 7 to 4 and
abstentions from 267 to 137. Centered false directions rose from 1 to 2
of 120. On the 78 Pratheepan photos, pooled raw mask IoU increased from
0.210 to 0.457 (nearest-cell expansion inside the circular guide).
Dominant regions increased from 22 to 27. On the 14 common detections,
mean center error fell from 18.26% to 11.30% of crop width. Unwanted
directions fell from 12 to 7. Group portraits and small areas remain hard.

A separate debug smoke test on a Pixel 6 API 36 Android emulator confirmed
INT8 inference on the first 40 sampled camera frames. Median synchronous
analysis time was 5.85 ms, with a 351 ms first frame. This timer covered
analyzeLumaGrid including inference, excluding sampling and initialization.
Cold-start stalls on the UI isolate remain a risk.

## Require skin evidence before showing a green ring

After cfc4277, a successful INT8 prediction must contain a dominant connected
component covering at least 20% of the guide and 25% of its central third.
This applies even when the color classifier accepts the frame. Displaced
patches can still give directional guidance. A missing runtime keeps manual
capture available and cannot turn the live ring green. Review still has the
legacy fallback. Existing lighting and blur checks remain active.

Paired JPEG results against cfc4277 with unchanged weights follow. The first
1,240 baseline decisions come from the previous run with matching SHA-256
hashes. The two new cohorts were run on both versions.

| Source | Count | Ready before | Ready after |
| --- | ---: | ---: | ---: |
| Previous skin close-ups | 840 | 647 | 639 |
| Previous objects | 400 | 4 | 2 |
| New wood | 60 | 13 | 3 |
| New carpet | 30 | 11 | 2 |
| New fabric | 30 | 4 | 0 |
| New leather | 30 | 7 | 1 |
| New painted surfaces | 30 | 6 | 1 |
| New tile | 30 | 10 | 3 |
| New wallpaper | 30 | 13 | 6 |
| New indoor furniture scenes | 60 | 1 | 0 |

The [MINC-2500 split 1 test set](https://huggingface.co/datasets/mcimpoi/minc-2500_split_1)
provided the 240 material crops. The 60 [COCO val2017](https://cocodataset.org/)
scenes have no person annotation and a largest instance of chair, couch, bed
or dining table. Selection used seed 23122026 and duplicate filtering.
These labels are proxies. The stress set intentionally emphasizes warm
materials. It does not estimate how often users encounter false positives.

For the previous 1,240 inputs, simulated BGRA/YUV420 accepted 632/629 skin
images (previously 638/635) and 2/3 objects (previously 5/6). On MINC they
accepted 9/12 materials (previously 64/65). Review matched the saved JPEG for
all 1,480 inputs. The 60 furniture controls used the capture path only.
The stricter gate trades eight fewer ready skin images for fewer incorrect
green rings. Patterned wallpaper and some wood still pass.

On a Pixel 6 API 36 emulator, an isolated harness replayed the two supplied
screenshots (floor and door) at three crop radii each, repeating each crop
for three frames. The previous tracker showed ready on all six. The new
tracker showed the missing-skin message on all six. JPEG review of the same
crops produced four missing-subject and two off-center warnings. With an
additional center crop to 72% of the width, two door JPEGs still passed.
This tests screenshot replay rather than raw sensor output. No screenshots
or benchmark photos are distributed.

## Center confidence and persistent edges

The next revision keeps the same INT8 weights. It averages raw probabilities
over the central 12×12 of the 24×24 output. A connected component alone can
pass the old threshold even when most scores barely exceed 0.25. Require a
central mean of 0.40. At 0.55 or above, a well-centered component with
sufficient chroma coverage can outweigh contrast or salience at the rim.
Exposure, sharpness, flat-frame and grid checks still apply.

A long horizontal or vertical edge on a low-color-variation surface can
indicate furniture. For this check, 10 of 12 consecutive five-sample
segments must show a consistent brightness step in the same direction.
This heuristic may also reject skin near a straight shadow or other boundary.

### Paired results against a8fe783

The 1,540 previous examples were used to select thresholds. Results on them
measure regression behavior. For the first 1,480, baseline JPEG decisions
came from the previous run with verified hashes. Both versions were run on
the remaining 60 indoor controls and all 240 new inputs.

The evaluation-only set uses seed 23122644 and contains 120 new
[SCIN](https://github.com/google-research-datasets/scin) close-ups from
distinct cases, excluding cases with any previous image. There are 20 per
US-estimated Monk level 1–6. New [MINC test](https://huggingface.co/datasets/mcimpoi/minc-2500_split_1)
examples include 30 wood and 15 each of carpet, fabric, leather, painted
surface, tile and wallpaper. Exact SHA-256 and perceptual duplicate checks
excluded previous benchmark images and PAD/COCO training examples. Thresholds
were fixed before examining results on these 240 images.

| Inputs | JPEG ready | BGRA ready | YUV420 ready |
| --- | ---: | ---: | ---: |
| Previous skin (840) | 639 → 702 | 632 → 692 | 629 → 690 |
| Previous objects (700) | 18 → 9 | 11 → 7 | 15 → 9 |
| New skin (120) | 82 → 98 | 76 → 97 | 76 → 94 |
| New materials (120) | 6 → 1 | 6 → 1 | 6 → 1 |

Among new JPEGs, 19 skin images became ready and three acquired warnings.
One carpet image still passed. No new wood image passed. With ready treated
as a proxy for skin, 217/240 matched the source labels vs 196/240 before.
These labels do not establish capture quality or clinical correctness.
Across all 1,780 images, a 90° rotation flipped 70 ready decisions vs 56
before, and stronger JPEG compression flipped 89 vs 81. All artificial dark
and bright variants and 1,779 blur variants triggered the expected warning
on each version. Physical hardware and new Monk levels 7–10 remain untested.

On a Pixel 6 API 36 emulator, replaying the same 81 live frames of the
virtual wooden door through both analyzers produced 70 ready frames before
and zero after. Three-frame stabilization yielded 46 vs zero green states.
These adjacent frames are correlated. Three supplied screenshots were also
tested at seven crop radii each, uncompressed and JPEG-encoded. Seven of 42
variants were ready before and none after. Screenshots were used in development.
