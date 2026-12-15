#!/usr/bin/env python3
"""Static GLSL, Iris directive, profile, and localization auditor for Blacklight: Warfront Shader."""

from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SHADERS_DIR = ROOT / "shaders"


def read_text(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8")


def parse_settings(settings_path: pathlib.Path) -> tuple[dict[str, list[str]], set[str]]:
    options: dict[str, list[str]] = {}
    bool_options: set[str] = set()
    for line in read_text(settings_path).splitlines():
        s = line.strip()
        m_const = re.match(r"^const\s+(?:int|float)\s+(\w+)\s*=\s*([^;]+);\s*//\s*\[([^\]]+)\]", s)
        if m_const:
            options[m_const.group(1)] = m_const.group(3).split()
            continue
        m_def_val = re.match(r"^#define\s+(\w+)\s+([^\s/]+)\s*//\s*\[([^\]]+)\]", s)
        if m_def_val:
            options[m_def_val.group(1)] = m_def_val.group(3).split()
            continue
        m_def_bool = re.match(r"^(?://)?#define\s+([A-Z][A-Z0-9_]+)\s*$", s)
        if m_def_bool and not m_def_bool.group(1).endswith("_GLSL"):
            bool_options.add(m_def_bool.group(1))
    return options, bool_options


def parse_lang(path: pathlib.Path) -> dict[str, str]:
    entries: dict[str, str] = {}
    for line in read_text(path).splitlines():
        s = line.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        entries[k.strip()] = v.strip()
    return entries


def check_balanced(text: str, rel: str, errors: list[str]) -> None:
    # Strip line and block comments before checking braces and preprocessor balance
    no_block = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    no_comments = re.sub(r"//.*", "", no_block)

    braces = 0
    parens = 0
    for ch in no_comments:
        if ch == "{":
            braces += 1
        elif ch == "}":
            braces -= 1
            if braces < 0:
                errors.append(f"{rel}: unmatched closing brace '}}'")
                return
        elif ch == "(":
            parens += 1
        elif ch == ")":
            parens -= 1
            if parens < 0:
                errors.append(f"{rel}: unmatched closing paren ')'")
                return
    if braces != 0:
        errors.append(f"{rel}: unbalanced curly braces (delta={braces})")
    if parens != 0:
        errors.append(f"{rel}: unbalanced parentheses (delta={parens})")

    depth = 0
    for idx, line in enumerate(no_block.splitlines(), 1):
        s = line.strip()
        if re.match(r"^#(if|ifdef|ifndef)\b", s):
            depth += 1
        elif re.match(r"^#endif\b", s):
            depth -= 1
            if depth < 0:
                errors.append(f"{rel}:{idx}: unmatched #endif")
                return
    if depth != 0:
        errors.append(f"{rel}: unbalanced preprocessor #if/#endif (delta={depth})")


INCLUDE_RE = re.compile(r'^\s*#include\s+"([^"]+)"', re.M)
DEFINE_RE = re.compile(r"(?m)^\s*#define\s+([A-Za-z_]\w*)")
OUT_RE = re.compile(r"layout\s*\(\s*location\s*=\s*(\d+)\s*\)\s*out\s+\w+\s+\w+\s*;")


def expand_includes(text: str, shaders_dir: pathlib.Path, _seen: set[str] | None = None) -> str:
    """Recursively inline local `#include "..."` targets (Iris resolves these too).

    Unknown / missing targets are left untouched; cycles are broken. This lets
    the static checks see `void main()` and `layout(location) out` declarations
    that a shader program pulls in from a shared `/lib/*.glsl`, which is exactly
    how the Distant Horizons `dh_terrain` / `dh_water` programs are written.
    """
    seen = _seen if _seen is not None else set()

    def repl(match: re.Match) -> str:
        target = match.group(1).lstrip("/")
        inc = shaders_dir / target
        if not inc.is_file():
            return match.group(0)
        key = str(inc.resolve())
        if key in seen:
            return ""
        seen.add(key)
        return expand_includes(read_text(inc), shaders_dir, seen)

    return INCLUDE_RE.sub(repl, text)


def active_source(text: str, extra_defined: set[str] | None = None) -> str:
    """Best-effort preprocessor filter keeping only lines that can be active.

    Handles `#ifdef` / `#ifndef` (exactly, using macros `#define`d in the
    combined source plus `extra_defined`). `#if` / `#elif` expressions are not
    evaluated; to avoid dropping real code we keep their contents conservatively
    and preserve `#else`/`#endif` structure. Good enough for `layout(location)`
    output discovery on this pack; real acceptance remains Iris driver linking.
    """
    defined = set(extra_defined or set())
    defined.update(DEFINE_RE.findall(text))

    out: list[str] = []
    # stack of (parent_active, branch_condition_true); conservative for unknown #if
    stack: list[tuple[bool, bool]] = []
    active = True
    for line in text.splitlines():
        s = line.strip()
        m = re.match(r"#ifdef\s+([A-Za-z_]\w*)", s)
        if m:
            cond = m.group(1) in defined
            stack.append((active, cond))
            active = active and cond
            continue
        m = re.match(r"#ifndef\s+([A-Za-z_]\w*)", s)
        if m:
            cond = m.group(1) not in defined
            stack.append((active, cond))
            active = active and cond
            continue
        if s.startswith("#if"):
            # Unknown expression: conservative, keep this branch active.
            stack.append((active, True))
            continue
        if s.startswith("#elif"):
            # Unknown expression: restore parent conservatively.
            if stack:
                parent, _ = stack[-1]
                stack[-1] = (parent, True)
                active = parent
            continue
        if s.startswith("#else"):
            if stack:
                parent, cond = stack[-1]
                active = parent and not cond
                stack[-1] = (parent, not cond)
            continue
        if s.startswith("#endif"):
            if stack:
                parent, _ = stack.pop()
                active = parent
            continue
        if active:
            out.append(line)
    return "\n".join(out)


def check_includes_and_glsl_rules(
    shader_files: list[pathlib.Path],
    float_macros: set[str],
    errors: list[str],
    warnings: list[str],
) -> None:
    for path in shader_files:
        rel = path.relative_to(SHADERS_DIR).as_posix()
        text = read_text(path)
        check_balanced(text, rel, errors)

        # Combined source = own file + recursively inlined local #includes, with
        # inactive `#ifdef`/`#ifndef` branches removed. `void main()` and
        # `layout(location) out` may live in a shared /lib/*.glsl (e.g. DH
        # dh_terrain/dh_water include lib/dh_surface.glsl / lib/dh_vertex.glsl),
        # so checks that search for those tokens must look at the combined
        # active source, not just the file's own text. `#version`, RENDERTARGETS
        # and `#include` itself are still checked on the raw file.
        combined = active_source(expand_includes(text, SHADERS_DIR))

        if path.suffix in (".vsh", ".fsh"):
            first_non_empty = next((l.strip() for l in text.splitlines() if l.strip()), "")
            if first_non_empty != "#version 330 compatibility":
                errors.append(f"{rel}: must start with '#version 330 compatibility', found '{first_non_empty}'")
            if "void main()" not in combined:
                errors.append(f"{rel}: missing void main()")
        elif path.suffix == ".csh":
            first_non_empty = next((l.strip() for l in text.splitlines() if l.strip()), "")
            if first_non_empty != "#version 430 compatibility":
                errors.append(f"{rel}: compute shader must start with '#version 430 compatibility', found '{first_non_empty}'")
            if "layout(local_size_x" not in text:
                errors.append(f"{rel}: compute shader missing layout(local_size_x=...) in;")
            if "const ivec3 workGroups" not in text:
                errors.append(f"{rel}: 3D compute shader missing explicit 'const ivec3 workGroups'")
            if "void main()" not in combined:
                errors.append(f"{rel}: compute shader missing void main()")

        # Check all #include paths exist
        for idx, line in enumerate(text.splitlines(), 1):
            m_inc = re.match(r'^\s*#include\s+"([^"]+)"', line)
            if m_inc:
                inc_target = m_inc.group(1).lstrip("/")
                if not (SHADERS_DIR / inc_target).is_file():
                    errors.append(f"{rel}:{idx}: missing #include target '{m_inc.group(1)}'")
            # Check float macros are never used inside #if
            m_if = re.match(r"^\s*#(?:if|elif)\s+(.+)", line)
            if m_if:
                expr = m_if.group(1).partition("//")[0]
                if re.search(r"(?<![\w.])(?:\d+\.\d*|\.\d+|\d+[eE][+-]?\d+)", expr):
                    errors.append(f"{rel}:{idx}: floating-point literal illegal in GLSL #if/#elif: {expr}")
                for fm in float_macros:
                    if re.search(rf"\b{re.escape(fm)}\b", expr):
                        errors.append(f"{rel}:{idx}: float macro '{fm}' used inside preprocessor #if/#elif")

        # Check RENDERTARGETS & layout(location = ...) consistency on fragment shaders
        if path.suffix == ".fsh":
            outs = OUT_RE.findall(combined)
            rt_match = re.search(r"/\*\s*RENDERTARGETS:\s*([0-9,\s]+)\*/", text)
            if path.name in ("final.fsh", "shadow.fsh"):
                if rt_match:
                    errors.append(f"{rel}: {path.name} must NOT declare RENDERTARGETS")
                if outs != ["0"]:
                    errors.append(f"{rel}: expected single layout(location = 0) output, got {outs}")
            else:
                if not rt_match:
                    errors.append(f"{rel}: missing /* RENDERTARGETS: ... */ directive")
                else:
                    rts = [x.strip() for x in rt_match.group(1).split(",") if x.strip()]
                    expected_locs = [str(i) for i in range(len(rts))]
                    # Iris matches outputs by `location`, not declaration order;
                    # outputs are numbered 0..N-1 and N must equal RENDERTARGETS count.
                    if sorted(outs, key=int) != expected_locs:
                        errors.append(
                            f"{rel}: layout(location) outputs {outs} do not match RENDERTARGETS count {rts}"
                        )
            # Check gl_FragData is not mixed with layout(location) out
            if "gl_FragData" in text and outs:
                errors.append(f"{rel}: mixes deprecated gl_FragData with layout(location) out")

        # Check Blacklight R12 AFTER_ENTITIES safety invariants (on comment-stripped code)
        code_no_comments = re.sub(r"//.*", "", re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL))
        if path.name == "gbuffers_beaconbeam.fsh":
            if not re.search(r"if\s*\(\s*tex\.a\s*<=\s*0\.001\s*\)\s*discard\s*;", code_no_comments):
                errors.append(f"{rel}: missing tex.a <= 0.001 discard (breaks BattlefieldSkylineRenderer soft cones/smoke!)")
        if path.name == "composite.fsh":
            if "RGBA16F" not in text:
                errors.append(f"{rel}: missing RGBA16F colortex format declarations")
            if "depth >= 0.9999" not in text and "depth < 0.9999" not in text:
                warnings.append(f"{rel}: verify depth==1.0 sky/CityMassing protection guard")

        # Check hardware shadow filtering consistency (v3.0: shadowHardwareFiltering0=false raw depth for PCSS, shadowHardwareFiltering1=true HW PCF!)
        if "shadowtex0" in text and "sampler2DShadow shadowtex0" in text:
            errors.append(f"{rel}: shadowHardwareFiltering0=false requires raw sampler2D for shadowtex0 (PCSS blocker search)")
        if "shadowtex1" in text and "sampler2D shadowtex1" in text:
            errors.append(f"{rel}: shadowHardwareFiltering1=true requires sampler2DShadow for shadowtex1")

        # Check gbuffers_basic never reads missing vertex attributes
        if path.name == "gbuffers_basic.vsh":
            for forbidden in ("gl_Normal", "gl_MultiTexCoord0", "gl_MultiTexCoord1", "mc_Entity"):
                if forbidden in text:
                    errors.append(f"{rel}: POSITION_COLOR basic shader must not reference {forbidden}")

        # Guard against reserved GLSL 430 keyword identifiers (e.g. 'packed')
        if re.search(r"\bpacked\b", code_no_comments):
            errors.append(f"{rel}: 'packed' is a reserved GLSL keyword and cannot be used as a variable/parameter name")


def check_properties_and_lang(
    options: dict[str, list[str]],
    bool_options: set[str],
    errors: list[str],
    warnings: list[str],
) -> None:
    props_path = SHADERS_DIR / "shaders.properties"
    props_text = read_text(props_path)

    fixed = {
        "alphaTest.gbuffers_beaconbeam": "off",
        "blend.gbuffers_water.colortex1": "off",
        "blend.gbuffers_textured.colortex1": "off",
        "separateAo": "true",
        "voxelizeLightBlocks": "true",
        "shadowTranslucent": "false",
        "shadowBlockEntities": "false",
    }
    for key, value in fixed.items():
        observed = re.findall(rf"(?m)^\s*{re.escape(key)}\s*=\s*(\S+)\s*$", props_text)
        if observed != [value]:
            errors.append(f"shaders.properties: expected {key}={value}, found {observed}")

    all_opts = set(options.keys()) | bool_options
    profiles_found: set[str] = set()
    screens_referenced: set[str] = set()
    screens_defined: set[str] = set()
    opts_in_screens: set[str] = set()
    custom_images: list[str] = []
    valid_pixel_formats = {"RED", "RG", "RGB", "RGBA", "RED_INTEGER", "RG_INTEGER", "RGB_INTEGER", "RGBA_INTEGER"}
    valid_pixel_types = {"UNSIGNED_BYTE", "BYTE", "UNSIGNED_SHORT", "SHORT", "UNSIGNED_INT", "INT", "HALF_FLOAT", "FLOAT"}

    for idx, line in enumerate(props_text.splitlines(), 1):
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        if "=" not in s:
            errors.append(f"shaders.properties:{idx}: malformed line without '=': {s}")
            continue
        k, v = [p.strip() for p in s.split("=", 1)]
        if k.startswith("profile."):
            pname = k.split(".", 1)[1]
            profiles_found.add(pname)
            for token in v.split():
                if ":" in token:
                    opt, val = token.split(":", 1)
                    if opt not in options:
                        errors.append(f"shaders.properties:{idx}: profile.{pname} unknown option '{opt}'")
                    elif val not in options[opt]:
                        errors.append(
                            f"shaders.properties:{idx}: profile.{pname} value '{val}' not in {opt} choices {options[opt]}"
                        )
                else:
                    bname = token.lstrip("!")
                    if bname not in bool_options:
                        errors.append(f"shaders.properties:{idx}: profile.{pname} unknown bool option '{bname}'")
        elif k == "screen":
            for tok in v.split():
                if tok.startswith("[") and tok.endswith("]"):
                    screens_referenced.add(tok[1:-1])
        elif k.startswith("screen.") and not k.endswith(".columns"):
            sname = k.split(".", 1)[1]
            screens_defined.add(sname)
            for tok in v.split():
                if tok in ("<empty>", "<profile>", "*"):
                    continue
                if tok not in all_opts:
                    errors.append(f"shaders.properties:{idx}: screen.{sname} references unknown option '{tok}'")
                opts_in_screens.add(tok)
        elif k == "sliders":
            for tok in v.split():
                if tok not in options:
                    errors.append(f"shaders.properties:{idx}: slider references unknown option '{tok}'")
        elif k.startswith("image."):
            custom_images.append(k)
            parts = v.split()
            if len(parts) != 9:
                errors.append(f"shaders.properties:{idx}: 3D custom image '{k}' must have 9 tokens, got {len(parts)}")
            else:
                _sampler, pfmt, _ifmt, ptype, clear_b, rel_b, w, h, d = parts
                if pfmt not in valid_pixel_formats:
                    errors.append(f"shaders.properties:{idx}: invalid PixelFormat '{pfmt}' in {k}")
                if ptype not in valid_pixel_types:
                    errors.append(f"shaders.properties:{idx}: invalid PixelType '{ptype}' in {k}")
                if clear_b not in ("true", "false") or rel_b not in ("true", "false"):
                    errors.append(f"shaders.properties:{idx}: clear/isRelative must be true/false in {k}")
                if not all(dim.isdigit() and int(dim) > 0 for dim in (w, h, d)):
                    errors.append(f"shaders.properties:{idx}: 3D image dimensions must be positive ints in {k}")

    if len(custom_images) > 16:
        errors.append(f"shaders.properties: too many custom images ({len(custom_images)} > 16 Iris limit)")

    for req_profile in ("PERFORMANCE", "BALANCED", "CINEMATIC"):
        if req_profile not in profiles_found:
            errors.append(f"shaders.properties: missing required profile '{req_profile}'")
    if screens_referenced != screens_defined:
        errors.append(f"shaders.properties: referenced screens {screens_referenced} != defined screens {screens_defined}")

    unlisted = all_opts - opts_in_screens
    if unlisted:
        warnings.append(f"Options defined in settings.glsl but not exposed in any Iris screen: {sorted(unlisted)}")

    en = parse_lang(SHADERS_DIR / "lang" / "en_us.lang")
    zh = parse_lang(SHADERS_DIR / "lang" / "zh_cn.lang")
    if set(en.keys()) != set(zh.keys()):
        only_en = sorted(set(en.keys()) - set(zh.keys()))
        only_zh = sorted(set(zh.keys()) - set(en.keys()))
        errors.append(f"Localization mismatch! only_en={only_en}, only_zh={only_zh}")

    for pname in profiles_found:
        for lang_name, d in (("en_us", en), ("zh_cn", zh)):
            if f"profile.{pname}" not in d:
                errors.append(f"lang/{lang_name}.lang: missing key profile.{pname}")
    for sname in screens_defined:
        for lang_name, d in (("en_us", en), ("zh_cn", zh)):
            if f"screen.{sname}" not in d:
                errors.append(f"lang/{lang_name}.lang: missing key screen.{sname}")
    for opt in all_opts:
        for lang_name, d in (("en_us", en), ("zh_cn", zh)):
            if f"option.{opt}" not in d:
                errors.append(f"lang/{lang_name}.lang: missing key option.{opt}")


def main() -> int:
    errors: list[str] = []
    warnings: list[str] = []

    settings_path = SHADERS_DIR / "lib" / "settings.glsl"
    options, bool_options = parse_settings(settings_path)
    float_macros = {k for k, vals in options.items() if any("." in v for v in vals)}

    shader_files = sorted(
        p for p in SHADERS_DIR.rglob("*") if p.is_file() and p.suffix in (".vsh", ".fsh", ".csh", ".glsl")
    )
    check_includes_and_glsl_rules(shader_files, float_macros, errors, warnings)
    check_properties_and_lang(options, bool_options, errors, warnings)

    # Check paired .vsh/.fsh in root and multi-dimension folders (world-1, world1) + exact varying out/in interface match
    pair_dirs = [SHADERS_DIR] + sorted(p for p in SHADERS_DIR.iterdir() if p.is_dir() and p.name.startswith("world"))
    total_paired = 0
    for d in pair_dirs:
        vsh_stems = {p.stem for p in d.glob("*.vsh")}
        fsh_stems = {p.stem for p in d.glob("*.fsh")}
        prefix = "" if d == SHADERS_DIR else f"{d.name}/"
        if vsh_stems != fsh_stems:
            errors.append(
                f"{prefix}Unpaired shader programs: vsh-only={sorted(vsh_stems - fsh_stems)}, fsh-only={sorted(fsh_stems - vsh_stems)}"
            )
        total_paired += len(vsh_stems & fsh_stems)
        for stem in sorted(vsh_stems & fsh_stems):
            vsh_txt = re.sub(r"//.*", "", re.sub(r"/\*.*?\*/", "", read_text(d / f"{stem}.vsh"), flags=re.DOTALL))
            fsh_txt = re.sub(r"//.*", "", re.sub(r"/\*.*?\*/", "", read_text(d / f"{stem}.fsh"), flags=re.DOTALL))
            v_outs = {name: typ for typ, name in re.findall(r"(?:^|\n)\s*(?:flat\s+|noperspective\s+|smooth\s+)?out\s+(\w+)\s+(\w+)\s*;", vsh_txt)}
            f_ins = {name: typ for typ, name in re.findall(r"(?:^|\n)\s*(?:flat\s+|noperspective\s+|smooth\s+)?in\s+(\w+)\s+(\w+)\s*;", fsh_txt)}
            for name, typ in f_ins.items():
                if name not in v_outs:
                    errors.append(f"{prefix}{stem}: fragment input '{typ} {name}' not declared as vertex output")
                elif v_outs[name] != typ:
                    errors.append(f"{prefix}{stem}: varying type mismatch for '{name}': vsh={v_outs[name]} vs fsh={typ}")

    csh_count = sum(1 for p in shader_files if p.suffix == ".csh")
    print(f"Audited {len(shader_files)} shader/lib files ({total_paired} paired programs, {csh_count} compute shaders), "
          f"{len(options)} value options, {len(bool_options)} bool options.")
    if warnings:
        print("WARNINGS:")
        for w in warnings:
            print(f"  [WARN] {w}")
    if errors:
        print("ERRORS:")
        for e in errors:
            print(f"  [FAIL] {e}")
        return 1
    print("AUDIT PASS: 0 errors, 0 critical issues.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
