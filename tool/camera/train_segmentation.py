"""Train and export the 96x96 skin segmenter with TensorFlow 2.15.1 CPU."""
import os
import sys
from pathlib import Path
import numpy as np

os.environ.setdefault("TF_NUM_INTRAOP_THREADS", "4")
os.environ.setdefault("TF_NUM_INTEROP_THREADS", "1")
import tensorflow as tf
from tensorflow.keras import layers as L

tf.keras.utils.set_random_seed(2901)
data = np.load(sys.argv[1])
x = data["x"].astype(np.float32) / 127.5 - 1
y = data["y"][..., None].astype(np.float32) / 255
val = data["valid"]
# Mirror the inscribed guide. Its four unused corners are neutral gray.
axis = (np.arange(96) - 47.5) / 47.5
outside = np.hypot(axis[:, None], axis[None, :]) > 1
x[:, outside, :] = 0
y[:, outside[2::4, 2::4], :] = 0
backbone = tf.keras.applications.MobileNetV3Small(
    input_shape=(96, 96, 3), alpha=1.0, minimalistic=True, weights="imagenet",
    include_top=False, include_preprocessing=False)
backbone.trainable = False
# Use three spatial scales, omitting the ImageNet classification tail.
taps = [backbone.get_layer(name).output for name in (
    "expanded_conv/project/BatchNorm", "expanded_conv_2/Add", "expanded_conv_7/Add")]
encoder = tf.keras.Model(backbone.input, [L.AveragePooling2D(4)(backbone.input)] + taps)
print(encoder.output_shape, flush=True)
features = encoder.predict(x, batch_size=32, verbose=0)
inputs = [L.Input(shape=f.shape[1:]) for f in features]
pyramid = []
for inp in inputs:
    z = L.Conv2D(12, 1, use_bias=False)(inp)
    z = L.ReLU(6)(L.BatchNormalization()(z))
    if z.shape[1] != 24:
        z = L.UpSampling2D(24 // z.shape[1], interpolation="bilinear")(z)
    pyramid.append(z)
z = L.Concatenate()(pyramid)
for filters in (24, 16):
    z = L.SeparableConv2D(filters, 3, padding="same", use_bias=False)(z)
    z = L.ReLU(6)(L.BatchNormalization()(z))
decoder = tf.keras.Model(inputs, L.Conv2D(1, 1, activation="sigmoid")(z))
decoder.compile(optimizer=tf.keras.optimizers.Adam(.003), loss="binary_crossentropy",
                metrics=[tf.keras.metrics.BinaryIoU(target_class_ids=[1])])
decoder.fit([f[~val] for f in features], y[~val], batch_size=48, epochs=16,
            validation_data=([f[val] for f in features], y[val]),
            callbacks=[tf.keras.callbacks.EarlyStopping(monitor="val_loss", patience=4,
                                                         restore_best_weights=True)], verbose=2)
model = tf.keras.Model(encoder.input, decoder(encoder.output, training=False))
model.save(Path(sys.argv[2]).with_suffix(".keras"))
converter = tf.lite.TFLiteConverter.from_keras_model(model)
converter.optimizations = [tf.lite.Optimize.DEFAULT]
calibration = np.random.default_rng(2901).choice(np.where(~val)[0], 128, replace=False)
converter.representative_dataset = lambda: ([x[i:i+1]] for i in calibration)
converter.target_spec.supported_ops = [tf.lite.OpsSet.TFLITE_BUILTINS_INT8]
converter.inference_input_type = tf.int8
converter.inference_output_type = tf.int8
blob = converter.convert()
interpreter = tf.lite.Interpreter(model_content=blob, num_threads=2)
interpreter.allocate_tensors()
assert not any(t["dtype"] == np.float32 for t in interpreter.get_tensor_details())
src, dst = interpreter.get_input_details()[0], interpreter.get_output_details()[0]
print([(t["shape"], t["dtype"], t["quantization"]) for t in (src,dst)])
scale, zero = src["quantization"]
out_scale, out_zero = dst["quantization"]
scores = []
for i in np.where(val)[0]:
    interpreter.set_tensor(src["index"], np.clip(np.rint(x[i:i+1] / scale + zero), -128, 127).astype(np.int8))
    interpreter.invoke()
    scores.append((interpreter.get_tensor(dst["index"])[0].astype(float) - out_zero) * out_scale)
for threshold in (.2,.25,.3,.35,.4,.45,.5,.55,.6,.65,.7,.75,.8):
    pred, truth = np.array(scores) >= threshold, y[val] >= .5
    print(threshold, (pred & truth).sum() / (pred | truth).sum())
Path(sys.argv[2]).write_bytes(blob)
