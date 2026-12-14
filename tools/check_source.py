#!/usr/bin/env python3
"""Local static gate: C99 forward declarations, plist validity, GlassPlatter geometry, and arm64/arm64e clang syntax check."""

import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def check_c99_forward_decls() -> None:
    src_files = [
        os.path.join(ROOT, "Sources", "LiquidAlertRuntime.m"),
        os.path.join(ROOT, "Sources", "LiquidAlertGlassView.m"),
        os.path.join(ROOT, "Sources", "Tweak.m"),
        os.path.join(ROOT, "Prefs", "LiquidAlertPrefsController.m"),
    ]
    def_re = re.compile(r"^\s*static\s+[\w\s\*<>]+\b([A-Za-z_]\w*)\s*\([^;]*\)\s*\{")
    decl_re = re.compile(r"^\s*static\s+[\w\s\*<>]+\b([A-Za-z_]\w*)\s*\([^)]*\)\s*;")

    errors = []
    for path in src_files:
        with open(path, "r", encoding="utf-8") as fp:
            lines = fp.readlines()

        decls = {}
        defs = {}
        for idx, line in enumerate(lines, 1):
            m = decl_re.match(line)
            if m:
                decls.setdefault(m.group(1), idx)
            m = def_re.match(line)
            if m:
                defs[m.group(1)] = idx

        for fn, def_line in defs.items():
            # Skip __attribute__((constructor)) entry point
            if def_line > 1 and "constructor" in lines[def_line - 2]:
                continue
            call_re = re.compile(rf"\b{re.escape(fn)}\s*\(")
            first_use = None
            for idx, line in enumerate(lines, 1):
                if idx == def_line:
                    break
                if idx == decls.get(fn):
                    continue
                if line.strip().startswith("//"):
                    continue
                if call_re.search(line):
                    first_use = idx
                    break
            if first_use is not None and (fn not in decls or decls[fn] > first_use):
                errors.append(
                    f"{os.path.relpath(path, ROOT)}: static function '{fn}' used at line {first_use} before definition at line {def_line} without forward declaration"
                )

    if errors:
        raise RuntimeError("C99 forward declaration check failed:\n" + "\n".join(errors))
    print("[OK] C99 forward declarations verified across all ObjC sources")


def check_plists() -> None:
    plists = [
        "Packaging/LiquidAlert.plist",
        "Packaging/libSandy_rootless.plist",
        "Packaging/libSandy_roothide.plist",
        "Prefs/entry.plist",
        "Prefs/Resources/Info.plist",
        "Prefs/Resources/Root.plist",
    ]
    for rel in plists:
        full = os.path.join(ROOT, rel)
        with open(full, "rb") as fp:
            data = plistlib.load(fp)
        assert isinstance(data, dict) and len(data) > 0, f"Empty plist: {rel}"
    print(f"[OK] {len(plists)} plist files parsed cleanly")


def check_preferences_stub() -> None:
    stub_path = os.path.join(ROOT, "Prefs", "Stubs", "Preferences.framework", "Preferences.tbd")
    with open(stub_path, "r", encoding="utf-8") as fp:
        stub = fp.read()
    target_lists = re.findall(r"targets:\s*\[([^]]+)\]", stub)
    assert len(target_lists) == 2, "Preferences stub must declare file and export targets"
    for targets in target_lists:
        assert {t.strip() for t in targets.split(",")} == {"arm64-ios", "arm64e-ios"}, (
            "Preferences exports must cover both arm64 and arm64e"
        )
    classes = re.search(r"objc-classes:\s*\[([^]]+)\]", stub)
    assert classes and {t.strip() for t in classes.group(1).split(",")} >= {
        "PSListController", "PSSpecifier"
    }, "Missing Preferences class exports"
    ivars = re.search(r"objc-ivars:\s*\[([^]]+)\]", stub)
    assert ivars and "PSListController._specifiers" in {
        t.strip() for t in ivars.group(1).split(",")
    }, "Missing _OBJC_IVAR_$_PSListController._specifiers export"
    print("[OK] Preferences classes & _specifiers ivar exported for both architectures")


def check_glass_platter() -> None:
    root = Path(ROOT)
    renderer = (root / "Sources/LiquidAlertGlassView.m").read_text()
    hooks = (root / "Sources/Tweak.m").read_text()
    builder = (root / "tools/build.py").read_text()
    assert not list((root / "Sources").glob("*.metal"))
    for forbidden in ("<Metal/", "captureBackdrop", "drawViewHierarchy", "metallib", '"-framework", "Metal"'):
        assert forbidden not in renderer + hooks + builder, forbidden
    for required in ('UIBlurEffectStyleSystemUltraThinMaterialDark', 'UIBlurEffectStyleSystemUltraThinMaterialLight',
                     '@"plusL"', 'LAGPSampleRim', 'shadowPath', 'NSCache'):
        assert required in renderer, required
    assert "[style.chrome applyToView:view body:view.bounds radius:radius dark:dark]" in hooks
    assert "[style.chrome detach]" in hooks
    with (root / "Prefs/Resources/Root.plist").open("rb") as fp:
        keys = {item.get("key") for item in plistlib.load(fp)["items"]}
    assert {"BlurRadius", "TintStrength", "BendDepth"}.isdisjoint(keys)
    assert "CornerRadius" in keys
    for name in ("LICENSE-GlassDialog", "LICENSE-GlassPlatter", "NOTICE-GlassPlatter"):
        assert (root / name).is_file() and name in builder
    cc = shutil.which("cc") or shutil.which("clang")
    if not cc:
        raise RuntimeError("C compiler required for GlassPlatter geometry checks")
    with tempfile.TemporaryDirectory() as td:
        exe = str(Path(td) / "platter-math")
        subprocess.run([cc, "-std=c11", "-Wall", "-Wextra", "-Werror", "-O2", "-I", str(root / "Sources"),
                        str(root / "tools/test_platter_math.c"), "-lm", "-o", exe], check=True)
        subprocess.run([exe], check=True)
    print("[OK] GlassPlatter source, settings, notices and no snapshot/Metal dependencies")


def check_clang_syntax() -> None:
    clang = shutil.which("clang-19") or shutil.which("clang")
    if not clang:
        print("[SKIP] clang not found")
        return

    sdk_candidates = [
        "/opt/theos/sdks/iPhoneOS16.5.sdk",
        "/tmp/sdk/iPhoneOS16.5.sdk",
        "/tmp/qqsdk/iPhoneOS16.5.sdk",
    ]
    sdk = next((p for p in sdk_candidates if os.path.isdir(p)), None)
    if not sdk:
        print("[SKIP] iPhoneOS SDK not found locally")
        return

    sources = [
        "Sources/LiquidAlertRuntime.m",
        "Sources/LiquidAlertGlassView.m",
        "Sources/Tweak.m",
        "Prefs/LiquidAlertPrefsController.m",
    ]
    checked = 0
    for arch, triple in (("arm64", "arm64-apple-ios15.0"), ("arm64e", "arm64e-apple-ios15.0")):
        for rel in sources:
            full = os.path.join(ROOT, rel)
            cmd = [
                clang,
                "-fsyntax-only",
                "-target", triple,
                "-isysroot", sdk,
                "-fobjc-arc",
                "-Wall", "-Wextra", "-Werror",
                "-Wno-unused-command-line-argument",
                full,
            ]
            res = subprocess.run(cmd, capture_output=True, text=True)
            if res.returncode != 0:
                raise RuntimeError(f"Syntax check failed for {rel} ({arch}):\n{res.stderr}")
            checked += 1
    print(f"[OK] {checked}/{checked} dual-arch (arm64 + arm64e) clang -Wall -Wextra -Werror syntax checks passed")


def check_alert_lifecycle() -> None:
    with open(os.path.join(ROOT, "Sources", "Tweak.m"), encoding="utf-8") as fp:
        src = fp.read()
    assert "@selector(viewDidAppear:)" not in src, "Late masking can flash the stock alert"
    assert not re.search(r"\bwindow\s+(?:addSubview|insertSubview):|\broot\.hidden\s*=", src), (
        "Do not mount on UIWindow or hide the stock controller's root view"
    )
    assert "alert.presentationController.containerView" in src
    assert "presentViewController:animated:completion:" not in src and "gPresent" not in src
    assert "dismissViewControllerAnimated:" not in src and "handler(action)" not in src, (
        "Selection must return to UIKit with the original action"
    )
    init = src.split("static void LiquidAlertInit(void)", 1)[1]
    hooks = init.index("LAReplace(")
    assert 'strcmp(process,"SpringBoard")==0' in init[:hooks]
    assert 'isEqualToString:@"com.apple.springboard"' in init[:hooks]
    assert "dispatch_once(&once" in init[:hooks]
    desktop = init.split("if (desktop) {", 1)[1].split("gAppLayout=", 1)[0]
    assert desktop.count("LAReplace(") == 1 and "LAReplace(sb,layout,(IMP)LADesktopDidLayout)" in desktop
    assert 'objc_getClass("_SBAlertController")' in desktop and "return; // Never install" in desktop
    assert "!config.desktopAppearance" in desktop.split("LAReplace(", 1)[0]
    desktop_layout = src.split("static void LADesktopDidLayout(", 1)[1].split("static void LAWillAppear(", 1)[0]
    assert "gDesktopLayout)(alert,sel);" in desktop_layout and "config.desktopAppearance && LADesktopAlertAllowed(alert)" in desktop_layout
    assert not re.search(r"captureBackdrop|nativeMask|addSubview|kPane|LANativeActionSelector", desktop_layout)
    allow = src.split("static BOOL LADesktopAlertAllowed(", 1)[1].split("static void LAAppDidLayout(", 1)[0]
    for required in ('object_getClass(alert)!=controller', 'object_getClass(item)!=itemClass',
                     'strcmp(ivar_getTypeEncoding(field),@encode(pid_t))', 'origin>0 && origin==getpid()'):
        assert required in allow, f"Missing desktop allowlist guard: {required}"
    assert "candidate) return nil" in src, "Ambiguous native card must be left alone"
    assert "!alert.textFields.count && LACommonEligible(alert,config)" in src, "No overlay for native inputs"
    with open(os.path.join(ROOT, "Prefs", "Resources", "Root.plist"), "rb") as fp:
        items = plistlib.load(fp)["items"]
    assert [i["default"] for i in items if i.get("key") == "DesktopAppearance"] == [False]
    assert sum(i.get("action") == "previewInput:" for i in items) == 1
    with open(os.path.join(ROOT, "Sources", "LiquidAlertConfig.h"), encoding="utf-8") as fp:
        assert re.search(r"^#define LA_DEFAULT_DESKTOP_APPEARANCE NO$", fp.read(), re.M)
    print("[OK] Alert lifecycle: native presentation preserved, desktop opt-in and isolated, input fallback guarded")


def main() -> None:
    check_c99_forward_decls()
    check_alert_lifecycle()
    check_plists()
    check_preferences_stub()
    check_glass_platter()
    check_clang_syntax()
    print("ALL_CHECKS_PASSED")


if __name__ == "__main__":
    main()
