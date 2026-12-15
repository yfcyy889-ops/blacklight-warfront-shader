#!/usr/bin/env python3
"""Portable builder for the optional Blacklight-Warfront-Red-Zone client compatibility JAR (Java 21).

Usage:
    python build.py --blacklight /path/to/Blacklight.jar --iris /path/to/iris.jar --libs-dir /path/to/neoforge-and-deps
"""
from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from uuid import uuid4
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

BASE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blacklight", type=Path, required=True, help="Path to Blacklight: Ascension NeoForge 1.21.1 JAR")
    parser.add_argument("--iris", type=Path, required=True, help="Path to Iris 1.8.14+ NeoForge 1.21.1 JAR")
    parser.add_argument("--libs-dir", type=Path, required=True, help="Directory containing NeoForge, GeckoLib, MixinExtras, and MC runtime JARs")
    parser.add_argument("--java-home", type=Path, default=None, help="Optional JDK 21 home (defaults to JAVA_HOME or PATH)")
    parser.add_argument("--version", default="1.0.2", help="Output archive version tag")
    args = parser.parse_args()

    java_home = args.java_home or (Path(os.environ["JAVA_HOME"]) if os.environ.get("JAVA_HOME") else None)
    javac_bin = str(java_home / "bin" / ("javac.exe" if os.name == "nt" else "javac")) if java_home else "javac"
    java_bin = str(java_home / "bin" / ("java.exe" if os.name == "nt" else "java")) if java_home else "java"

    dep_jars = [args.blacklight.resolve(), args.iris.resolve(), *sorted(args.libs_dir.resolve().rglob("*.jar"))]
    target = BASE / "build"
    target.mkdir(exist_ok=True)
    sources = BASE / "src"

    with tempfile.TemporaryDirectory(dir=target) as temp:
        work = Path(temp)
        classes = work / "classes"
        classes.mkdir()
        argfile = work / "compiler.args"
        argfile.write_text('-cp\n"' + os.pathsep.join(p.as_posix() for p in dep_jars) + '"\n', encoding="utf-8")

        javac = [javac_bin, "-J-Xmx384m", "-J-Dfile.encoding=UTF-8", "-proc:none", "-encoding", "UTF-8", "--release", "21"]
        subprocess.run([*javac, "-d", str(classes), "@" + str(argfile), *[str(p) for p in sorted((sources / "main/java").rglob("*.java"))]], check=True)

        tests = work / "tests"
        tests.mkdir()
        testpath = os.pathsep.join([tests.as_posix(), classes.as_posix(), *(p.as_posix() for p in dep_jars)])
        testargs = work / "test-classpath.args"
        testargs.write_text('-cp\n"' + testpath + '"\n', encoding="utf-8")
        subprocess.run([*javac, "@" + str(testargs), "-d", str(tests), *[str(p) for p in sorted((sources / "test/java").rglob("*.java"))]], check=True)

        for test in ["ZoneGridTest", "IrisContractTest"]:
            subprocess.run([java_bin, "-Xmx96m", "-cp", testpath, "io.warfront.redzone." + test], cwd=work, check=True)

        archive = work / f"Blacklight-Warfront-Red-Zone-{args.version}.jar"
        entries = {}
        for folder in (classes, sources / "main/resources"):
            for file in folder.rglob("*"):
                if file.is_file():
                    entries[file.relative_to(folder).as_posix()] = file.read_bytes()
        entries["META-INF/MANIFEST.MF"] = b"Manifest-Version: 1.0\r\n\r\n"
        with ZipFile(archive, "x") as out:
            for name, data in sorted(entries.items()):
                zi = ZipInfo(name, (2026, 1, 1, 0, 0, 0))
                zi.compress_type = ZIP_DEFLATED
                out.writestr(zi, data)
        with ZipFile(archive) as verify:
            if verify.testzip() is not None or set(verify.namelist()) != entries.keys():
                raise ValueError("Invalid compatibility JAR")

        destination = target / archive.name
        staged = target / f".{archive.name}.{uuid4().hex}.tmp"
        try:
            with archive.open("rb") as src_f, staged.open("xb") as dst_f:
                shutil.copyfileobj(src_f, dst_f)
            staged.replace(destination)
        finally:
            staged.unlink(missing_ok=True)
    print(f"{digest(destination)}  {destination}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
