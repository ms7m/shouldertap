#!/usr/bin/env python3
"""
Convert openWakeWord ONNX models to CoreML.
Run once to produce the .mlpackage files bundled into the app.

Usage:
  pip install coremltools onnx onnxruntime numpy
  python3 convert_models.py --wakeword alexa
  python3 convert_models.py --wakeword-onnx /path/to/custom.onnx

Outputs (in ./output/):
  embedding_model.mlpackage   - shared feature extractor
  <wakeword>.mlpackage        - classifier for your wake word
"""

import argparse
import os
import sys
import urllib.request

RELEASE = "v0.5.1"
BASE_URL = f"https://github.com/dscripka/openWakeWord/releases/download/{RELEASE}"
HF_BASE = "https://huggingface.co/davidscripka/openwakeword/resolve/main/onnx"

PRETRAINED_MODELS = {
    "alexa":        f"{HF_BASE}/alexa_v0.1.onnx",
    "hey_mycroft":  f"{HF_BASE}/hey_mycroft_v0.1.onnx",
    "hey_jarvis":   f"{HF_BASE}/hey_jarvis_v0.2.onnx",
    "hey_rhasspy":  f"{HF_BASE}/hey_rhasspy_v0.1.onnx",
    "current_time": f"{HF_BASE}/current_time_v0.1.onnx",
    "timer":        f"{HF_BASE}/timer_v0.1.onnx",
}

def download(url, dest):
    if os.path.exists(dest):
        print(f"  already exists: {dest}")
        return
    print(f"  downloading {url} → {dest}")
    urllib.request.urlretrieve(url, dest)

def convert_embedding(onnx_path, out_dir):
    import coremltools as ct
    import onnx

    print("\n[embedding] converting...")
    out_path = os.path.join(out_dir, "embedding_model.mlpackage")
    if os.path.exists(out_path):
        print(f"  already exists: {out_path}")
        return out_path

    # Input: (1, 76, 32, 1) mel frames
    model = ct.converters.onnx.convert(
        model=onnx_path,
        minimum_deployment_target=ct.target.macOS13,
        inputs=[ct.TensorType(name="input_1", shape=(1, 76, 32, 1))],
        outputs=[ct.TensorType(name="output_0")],
    )
    model.save(out_path)
    print(f"  saved: {out_path}")
    return out_path

def convert_wakeword(onnx_path, name, out_dir):
    import coremltools as ct

    print(f"\n[{name}] converting classifier...")
    out_path = os.path.join(out_dir, f"{name}.mlpackage")
    if os.path.exists(out_path):
        print(f"  already exists: {out_path}")
        return out_path

    # Input: (1, 16, 96) — 16 embeddings of 96 dims each
    model = ct.converters.onnx.convert(
        model=onnx_path,
        minimum_deployment_target=ct.target.macOS13,
        inputs=[ct.TensorType(name="input_1", shape=(1, 16, 96))],
        outputs=[ct.TensorType(name="output_0")],
    )

    # Add metadata
    model.short_description = f"openWakeWord classifier: {name}"
    model.user_defined_metadata["wakeword"] = name

    model.save(out_path)
    print(f"  saved: {out_path}")
    return out_path

def main():
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--wakeword", choices=list(PRETRAINED_MODELS.keys()),
                       help="Pre-trained wake word name")
    group.add_argument("--wakeword-onnx", metavar="PATH",
                       help="Path to custom wake word .onnx")
    parser.add_argument("--out", default="output", help="Output directory")
    args = parser.parse_args()

    try:
        import coremltools as ct
    except ImportError:
        print("ERROR: pip install coremltools onnx onnxruntime numpy")
        sys.exit(1)

    os.makedirs(args.out, exist_ok=True)
    cache = os.path.join(args.out, "cache")
    os.makedirs(cache, exist_ok=True)

    # Download embedding model
    emb_onnx = os.path.join(cache, "embedding_model.onnx")
    download(f"{BASE_URL}/embedding_model.onnx", emb_onnx)

    # Download or locate wake word model
    if args.wakeword:
        name = args.wakeword
        ww_onnx = os.path.join(cache, f"{name}.onnx")
        download(PRETRAINED_MODELS[name], ww_onnx)
    else:
        ww_onnx = args.wakeword_onnx
        name = os.path.splitext(os.path.basename(ww_onnx))[0]

    # Convert
    convert_embedding(emb_onnx, args.out)
    convert_wakeword(ww_onnx, name, args.out)

    print(f"\nDone! Copy these into ShoulderTap/ShoulderTap/Models/:")
    for f in os.listdir(args.out):
        if f.endswith(".mlpackage"):
            print(f"  {args.out}/{f}")

if __name__ == "__main__":
    main()
