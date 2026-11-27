#!/usr/bin/env python3
"""Decode the production evidence encoder with Pillow and compare every channel."""
from pathlib import Path
import os, subprocess, tempfile, random
from PIL import Image

root = Path(__file__).resolve().parents[1]
dotnet = os.environ.get("RO_DOTNET", "dotnet")
project = root / "test/windows/PngHarness/PngHarness.csproj"
subprocess.run([dotnet, "build", str(project), "-c", "Release", "--nologo"], check=True)
harness = project.parent / "bin/Release/net8.0/PngHarness.dll"
rng = random.Random(239)
images = [("alpha-random", Image.frombytes("RGBA", (17, 31), rng.randbytes(17 * 31 * 4))),
          ("single-pixel", Image.new("RGBA", (1, 1), (255, 21, 4, 0)))]
images += [(p.name, Image.open(p).convert("RGBA")) for p in sorted((root / "test/fixtures").glob("*.png"))]
timings = []
with tempfile.TemporaryDirectory() as directory:
    source, output = Path(directory) / "source.bgra", Path(directory) / "result.png"
    for name, im in images:
        source.write_bytes(im.tobytes("raw", "BGRA"))
        result = subprocess.run([dotnet, str(harness), str(im.width), str(im.height), str(source), str(output)],
                                check=True, capture_output=True, text=True)
        with Image.open(output) as decoded:
            decoded.load()
            assert decoded.size == im.size and decoded.convert("RGBA").tobytes() == im.tobytes(), name
        timings.append(float(result.stdout.strip()))
print(f"Lossless PNG round-trip passed: {len(images)} images, including transparent pixels; max encode {max(timings):.2f} ms (this host only)")
