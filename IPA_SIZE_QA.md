# IPA size optimization

Direct comparison of downloaded CI artifacts, inner IPA bytes and compressed ZIP entry sizes:

| | Panel quality #55 | Yume Glass #56 |
|---|---:|---:|
| IPA | 6,440,958 | 10,231,633 |
| Assets.car compressed | 944,633 | 4,786,843 |
| Hehe binary compressed | 5,288,168 | 5,288,168 |

Apple's native icon compiler includes full-size fallback renditions as well as native layers. Lowering the source PNG file sizes alone does not necessarily reduce the compiled assets. The optimized universal build uses Xcode's space-oriented asset compilation. An additional compact package uses actool device/OS filtering, not destructive binary editing, and retains the native glass art. All appearance variants are checked after compilation, and every non-icon file is verified byte-identical to the input unsigned IPA.

Build normally then run:

```bash
bash scripts/compact-ipa.sh dist/Hehe.ipa dist/Yume-iPhone17.ipa iPhone18,3
```

The compact output is for iPhone 17 (iPhone18,3), iOS 26 or newer, and must be signed after creation; the universal IPA remains compatible with other supported devices. Set YUME_THIN_OS_VERSION only when targeting a different resource baseline. Do not feed a signed IPA to the script. CI tests both builds; if thinning does not retain all icon variants or reduce actual IPA bytes, the script fails instead of producing an invalid package. Native device appearance still requires iPhone QA.

Apple documentation: asset catalog optimization in Build Settings Reference; app thinning in Doing Advanced Optimization to Further Reduce Your App's Size; actool device filter manual.
