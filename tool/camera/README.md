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
