# SHA-256 hashes from the Git LFS pointer files for the nine non-wallpaper
# binary assets required to build and run Olo. Fetching only these blobs via
# GitHub's media CDN avoids pulling 1.6 GB of wallpapers and 314 MB of
# docs/journal screenshots (and avoids GitHub's LFS batch API rate limits).
{
  "vendor/deep_filter/models/DeepFilterNet3_onnx.tar.gz" =
    "c94d91f70911001c946e0fabb4aa9adc37045f45a03b56008cb0c8244cb63616";
  "vendor/deep_filter/models/DeepFilterNet3_ll_onnx.tar.gz" =
    "5998e58e8ba0e09bb76986ef97b84afa065a571ef282d4a1222f341e3251cf3a";
  "vendor/ghostty-vt/lib/x86_64-linux-gnu/libghostty-vt.a" =
    "c06c69aab57a95eefb91250c9f6eb3792dbb1f6ced3e3fdf2d21a32b76ec300d";
  "vendor/ghostty-vt/lib/x86_64-linux-musl/libghostty-vt.a" =
    "71d044fafb7a145bfa2d47e9f0bfebd2d84052d14f383466cd197514e9024dc2";
  "vendor/ghostty-vt/lib/aarch64-linux-musl/libghostty-vt.a" =
    "03684847bad821cb5407f61c8d8548490d9054d516b2f6e486902ea8000a3633";
  "data/face/yunet.onnx" = "8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4";
  "data/face/sface.onnx" = "0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79";
  "data/ocr/text-detection.onnx" =
    "a917b23dbd9524b465df7e922641b3ff2981623df4ded5a0234004ef2fee7cfe";
  "data/ocr/text-recognition.onnx" =
    "86c145c2edb96c8caed5b1ebb8f44d706408922211451c309c625157dd6061c5";
}
