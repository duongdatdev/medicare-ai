# Offline skin close-up guidance

The camera and gallery use the same Dart implementation on a 96×96 sample.
A 6 → 8 → 1 MLP (65 learned parameters) scores color variation and edge
texture. The app also checks warm pixel coverage, lighting, sharpness and
framing. No model download, network call or platform-specific inference
library is involved. The user can still confirm an image after a warning.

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
