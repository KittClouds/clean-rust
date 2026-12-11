"""Convert exported encoder_fp32.onnx -> encoder_fp16.onnx with keep_io_types=True
so last_hidden_state stays FP32 on GPU for direct IoBinding into FP32 gather_boundary."""
from pathlib import Path
import sys
import onnx
from onnxruntime.transformers.float16 import convert_float_to_float16

sys.path.insert(0, str(Path(__file__).parent))
from export_fast_boundary import SAFE_FP32_OPS, _fix_constant_of_shape


def convert_dir(model_dir: Path) -> None:
    src = model_dir / "encoder_fp32.onnx"
    dst = model_dir / "encoder_fp16.onnx"
    print(f"Converting {src} -> {dst} (keep_io_types=True)...")
    model = onnx.load(str(src))
    model = convert_float_to_float16(
        model,
        keep_io_types=True,
        op_block_list=SAFE_FP32_OPS,
        disable_shape_infer=False,
    )
    fixed = _fix_constant_of_shape(model)
    onnx.save_model(model, str(dst), save_as_external_data=False)
    print(f"  OK: {dst.name} = {dst.stat().st_size / 1e6:.2f} MB (fixed={fixed})")


if __name__ == "__main__":
    for d in sys.argv[1:]:
        convert_dir(Path(d))
