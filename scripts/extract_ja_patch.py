#!/usr/bin/env python3
"""日本語フォークの配布 ZIP から ja-locale.patch（と mygui-cjk.patch）を作る。

使い方（プロジェクト直下で実行。外部ファイルを読むので -I を付ける）:
    python3 -I scripts/extract_ja_patch.py openmw-source-YYYYMMDD-ja-locale-beta.zip
    python3 -I scripts/extract_ja_patch.py ZIP --base openmw-0.51.0 --out generated/

手順（AGENTS.md も参照）:
  1. RELEASE.json の openmw_source.describe からベースのタグ（openmw-X.Y.Z）を決める（--base で上書きできる）
  2. 本家のクローン（--upstream、既定 ./upstream）から、そのタグの一時 worktree を作る
  3. ZIP を展開して上書きし、改行コード（CRLF）と実行ビットだけの差分を戻す
  4. 撮影ビルド（ja-shoot）・開発用・Windows 専用のものを除く
     - `[openmw-ja-port-hook] BEGIN: ja-shoot` ブロックは、`#ifdef OPENMW_JA_SHOOT ... #else X #endif`
       の X（通常ビルド側）を残す。1 回目の手作業では X まで消して dt の計算を失った
  5. 確認: ja-shoot が残っていないか、クリーンなベースに当たるか
  6. generated/ja-locale.patch と generated/mygui-cjk.patch を書き出す。前の版との差を表示する

作業用の一時ディレクトリ（--keep で残す）以外は書き換えない。本家のクローンには worktree を足して、最後に外す。
"""
from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# ---------------------------------------------------------------- 除外リスト
# 新しく足されたファイルで、パッチに含めないもの（fnmatch。ZIP の最上位からの相対パス）
EXCLUDE_ADDED = [
    "*.bak-*", ".pytest_cache/*", "PACKAGE_MANIFEST.tsv", "README_JA.txt", "RELEASE.json",
    # ja-shoot（撮影ビルド）
    "apps/openmw/mwlua/shoot*ja.*", "files/ja-shoot/*", "files/ja-shoot-dev/*",
    "scripts/ja_shoot*.py", "docs/JA_SHOOT.md",
    # 開発・配布・監査用
    "cmake/JapanesePortAudit.cmake", "scripts/japort_*", "scripts/package_japanese_release.py",
    "scripts/sync_mjl_runtime_data.py", "scripts/tests/*", "scripts/count_text.lua",
    "scripts/ts_mod.lua", "scripts/ui_mod.lua", "scripts/ui_rip.lua", "scripts/update_ui_ts.lua",
    # Windows 専用
    "*.bat", "*.ps1", "files/*_reset.cfg",
    # デバッグ
    "files/data-mw/voice_subtitle_probe.omwscripts", "files/data-mw/scripts/yampt/*",
]
# 変更されたファイルで、本家の版に戻すもの
REVERT_MODIFIED = [
    ".github/*", ".gitignore", "CI/before_script.msvc.sh",
    # ja-shoot 専用の dump 機能（GLES に無い glGetTexImage を使う）。中身は下の確認で表示する
    "apps/openmw/mwrender/globalmap.cpp", "apps/openmw/mwrender/globalmap.hpp",
    "apps/openmw/mwrender/localmap.cpp", "apps/openmw/mwrender/localmap.hpp",
]
KEEP_CRLF = (".bat", ".ps1")


def run(cmd, cwd=None, check=True, capture=True, env=None):
    r = subprocess.run(cmd, cwd=cwd, check=False, text=True, env=env,
                       stdout=subprocess.PIPE if capture else None,
                       stderr=subprocess.PIPE if capture else None)
    if check and r.returncode != 0:
        sys.exit(f"ERROR: {' '.join(map(str, cmd))}\n{r.stderr or ''}")
    return r


def git(*args, cwd, check=True, capture=True):
    return run(["git", *args], cwd=cwd, check=check, capture=capture)


def git_bytes(*args, cwd) -> bytes:
    """バイナリやUTF-8以外を含みうる出力（git show / git diff --binary）用"""
    r = subprocess.run(["git", *args], cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode != 0:
        sys.exit(f"ERROR: git {' '.join(args)}\n{r.stderr.decode(errors='replace')}")
    return r.stdout


def matches(path: str, patterns) -> bool:
    return any(fnmatch.fnmatch(path, p) for p in patterns)


def info(msg):
    print(f"==> {msg}", flush=True)


def warn(msg):
    print(f"WARNING: {msg}", flush=True)


# ---------------------------------------------------------------- ja-shoot の除去
def strip_shoot_hooks(text: str, path: str) -> tuple[str, int]:
    """`[openmw-ja-port-hook] BEGIN: ja-shoot` 〜 `END` を除く。`#else` 側（通常ビルド）は残す。"""
    lines = text.split("\n")
    out, removed, i = [], 0, 0
    while i < len(lines):
        if "[openmw-ja-port-hook] BEGIN: ja-shoot" not in lines[i]:
            out.append(lines[i])
            i += 1
            continue
        j = i + 1
        while j < len(lines) and "[openmw-ja-port-hook] END" not in lines[j]:
            j += 1
        if j == len(lines):
            sys.exit(f"ERROR: {path}:{i + 1}: ja-shoot ブロックの END が無い")
        out.extend(keep_non_shoot_branch(lines[i + 1:j], path, i + 2))
        removed += 1
        i = j + 1
    return "\n".join(out), removed


def keep_non_shoot_branch(body: list[str], path: str, first_line: int) -> list[str]:
    """ブロック内の `#ifdef OPENMW_JA_SHOOT` の外と `#else` 側を返す。プリプロセッサの入れ子を数える。"""
    kept, depth, state = [], 0, None  # state: None=外, "shoot", "else"
    for n, line in enumerate(body):
        s = line.strip()
        if state is None:
            if re.match(r"#\s*if(def)?\s+.*OPENMW_JA_SHOOT", s) or re.match(r"#\s*if\s+defined\(OPENMW_JA_SHOOT\)", s):
                state, depth = "shoot", 0
                continue
            if s.startswith("#") or s.startswith("//") or not s:
                continue  # ブロック直下のコメント・空行は捨てる
            sys.exit(f"ERROR: {path}:{first_line + n}: ja-shoot ブロックに #ifdef の外のコードがある。手で確認すること")
        if re.match(r"#\s*if", s):
            depth += 1
        elif re.match(r"#\s*endif", s):
            if depth == 0:
                state = None
                continue
            depth -= 1
        elif depth == 0 and re.match(r"#\s*(else|elif)", s):
            if s.startswith("#elif") or s.startswith("# elif"):
                sys.exit(f"ERROR: {path}:{first_line + n}: ja-shoot ブロックの #elif は未対応")
            state = "else"
            warn(f"{path}:{first_line + n}: ja-shoot ブロックの #else 側（通常ビルド）を残した")
            continue
        if state == "else":
            kept.append(line)
    if state is not None:
        sys.exit(f"ERROR: {path}: ja-shoot ブロックの #endif が無い")
    return kept


def strip_cmake_blocks(text: str) -> tuple[str, int]:
    """CMake の `# [openmw-ja-port-data] ja-shoot` 〜 endif() と、監査用 include、MSVC 用の collada 補正を除く。"""
    lines = text.split("\n")
    out, removed, i = [], 0, 0
    while i < len(lines):
        line = lines[i]
        if "[openmw-ja-port-data] ja-shoot" in line:
            j = i + 1
            while j < len(lines) and not lines[j].strip().startswith("endif()"):
                j += 1
            i, removed = j + 1, removed + 1
            if i < len(lines) and not lines[i].strip() and out and not out[-1].strip():
                i += 1
            continue
        if "[openmw-ja-port-hook] BEGIN: japanese fork audit" in line:
            j = i
            while j < len(lines) and "[openmw-ja-port-hook] END" not in lines[j]:
                j += 1
            i, removed = j + 1, removed + 1
            continue
        if line.startswith("if(MSVC AND COLLADA_DOM_ROOT_DIR)"):
            depth, j = 0, i
            while j < len(lines):
                s = lines[j].strip()
                if re.match(r"if\s*\(", s):
                    depth += 1
                elif re.match(r"endif\s*\(", s):
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            i, removed = j + 1, removed + 1
            if i < len(lines) and not lines[i].strip() and out and not out[-1].strip():
                i += 1
            continue
        out.append(line)
        i += 1
    return "\n".join(out), removed


# ---------------------------------------------------------------- MyGUI パッチ
def build_mygui_patch(src: Path, out: Path, cache: Path) -> None:
    ext = (src / "extern/CMakeLists.txt").read_text(encoding="utf-8")
    m = re.search(r"FetchContent_Declare\(mygui\s+URL\s+(\S+)\s+URL_HASH\s+SHA512=([0-9a-f]+)", ext)
    script = src / "scripts/apply_mygui_patch.cmake"
    if not m or not script.exists():
        warn("MyGUI の取得元か apply_mygui_patch.cmake が見つからない。mygui-cjk.patch は作らない")
        return
    url, sha = m.group(1), m.group(2)
    cache.mkdir(parents=True, exist_ok=True)
    archive = cache / url.rsplit("/", 1)[-1]
    if not archive.exists():
        info(f"MyGUI を取得: {url}")
        urllib.request.urlretrieve(url, archive)
    if hashlib.sha512(archive.read_bytes()).hexdigest() != sha:
        sys.exit(f"ERROR: {archive} の SHA512 が extern/CMakeLists.txt と一致しない")
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        tmp = Path(tmp)
        with zipfile.ZipFile(archive) as z:
            z.extractall(tmp / "x")
        top = next((tmp / "x").iterdir())
        shutil.copytree(top, tmp / "a")
        shutil.copytree(top, tmp / "b")
        run(["cmake", f"-DSOURCE_DIR={tmp / 'b'}", "-P", str(script)], capture=False)
        r = run(["diff", "-ruN", "a", "b"], cwd=tmp, check=False)
        if r.returncode not in (0, 1):
            sys.exit(f"ERROR: diff failed\n{r.stderr}")
        text = re.sub(r"^diff -ruN a/(\S+) b/\S+", r"diff -ruN a/\1 b/\1", r.stdout, flags=re.M)
        text = re.sub(r"^(---|\+\+\+) ([ab])/(\S+)\t.*$", r"\1 \2/\3", text, flags=re.M)
        out.write_text(text, encoding="utf-8")
    info(f"書き出し: {out}")


# ---------------------------------------------------------------- 本体
def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("zip", type=Path, help="日本語フォークのソース ZIP")
    ap.add_argument("--base", help="本家のタグ（既定: RELEASE.json から推定）")
    ap.add_argument("--upstream", type=Path, default=ROOT / "upstream", help="本家 OpenMW のクローン")
    ap.add_argument("--out", type=Path, default=ROOT / "generated", help="出力ディレクトリ")
    ap.add_argument("--keep", action="store_true", help="一時ディレクトリを残す（中身を確かめたいとき）")
    args = ap.parse_args()

    if not args.upstream.joinpath(".git").exists():
        info(f"本家をクローン: {args.upstream}")
        run(["git", "clone", "--filter=blob:none", "https://gitlab.com/OpenMW/openmw.git", str(args.upstream)],
            capture=False)

    work = Path(tempfile.mkdtemp(prefix="ja-extract-", dir=ROOT / "work" if (ROOT / "work").is_dir() else None))
    src_root, tree = work / "zip", work / "tree"
    try:
        info(f"ZIP を展開: {args.zip}")
        with zipfile.ZipFile(args.zip) as z:
            z.extractall(src_root)
        tops = [p for p in src_root.iterdir() if p.is_dir()]
        src = tops[0] if len(tops) == 1 else src_root

        base = args.base
        release = src / "RELEASE.json"
        if release.exists():
            rel = json.loads(release.read_text(encoding="utf-8-sig"))
            desc = rel.get("openmw_source", {}).get("describe", "")
            info(f"フォーク {rel.get('version')} / ベースの describe: {desc}")
            if not base:
                m = re.match(r"(openmw-\d+\.\d+\.\d+)", desc)
                base = m.group(1) if m else None
        if not base:
            sys.exit("ERROR: ベースのタグが決められない。--base openmw-X.Y.Z で指定すること")

        if git("rev-parse", "-q", "--verify", f"refs/tags/{base}", cwd=args.upstream, check=False).returncode:
            info(f"タグ {base} を取得")
            git("fetch", "--tags", "origin", cwd=args.upstream, capture=False)
        info(f"ベース: {base} ({git('rev-parse', '--short', base, cwd=args.upstream).stdout.strip()})")
        git("worktree", "add", "-q", "--detach", str(tree), base, cwd=args.upstream)

        # 3. 上書き（除外するものはコピーしない）
        info("フォークのファイルを上書き")
        added_skipped = 0
        for p in sorted(src.rglob("*")):
            rel_path = p.relative_to(src).as_posix()
            if p.is_dir():
                continue
            dst = tree / rel_path
            if not dst.exists() and matches(rel_path, EXCLUDE_ADDED):
                added_skipped += 1
                continue
            if dst.exists() and matches(rel_path, EXCLUDE_ADDED):
                continue  # 本家にもあるファイルが除外パターンに当たる場合（*.bat 等）は本家の版を保つ
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(p, dst)
        info(f"除外した新規ファイル: {added_skipped}")

        git("add", "-A", cwd=tree)
        status = git("diff", "--cached", "--name-status", cwd=tree).stdout.splitlines()

        # 改行コードと属性だけの差分を戻す / 実際の変更は本家の改行コードに合わせる
        reverted_eol = 0
        for line in status:
            st, path = line.split("\t", 1)
            f = tree / path
            if st == "M":
                if matches(path, REVERT_MODIFIED):
                    if path.startswith("apps/openmw/mwrender/"):
                        stat = git("diff", "--cached", "--stat", "--", path, cwd=tree).stdout.strip().splitlines()
                        warn(f"ja-shoot の dump 機能として本家に戻す: {stat[0] if stat else path}")
                    git("restore", "--staged", "--worktree", "--", path, cwd=tree)
                    continue
                numstat = git("diff", "--cached", "--numstat", "--", path, cwd=tree).stdout
                if numstat.startswith("-\t-\t"):
                    continue  # バイナリは -w が効かず「差分なし」に見えるので、そのまま残す
                if git("diff", "--cached", "--quiet", "--ignore-cr-at-eol", "-w", "--", path,
                       cwd=tree, check=False).returncode == 0:
                    git("restore", "--staged", "--worktree", "--", path, cwd=tree)
                    reverted_eol += 1
                    continue
                upstream = git_bytes("show", f"HEAD:{path}", cwd=tree)
                if b"\0" not in upstream[:8000] and b"\r" not in upstream:
                    data = f.read_bytes()
                    if b"\r\n" in data:
                        f.write_bytes(data.replace(b"\r\n", b"\n"))
            elif st == "A" and not path.endswith(KEEP_CRLF):
                data = f.read_bytes()
                if b"\0" not in data[:8000] and b"\r\n" in data:
                    f.write_bytes(data.replace(b"\r\n", b"\n"))
        info(f"改行コード・属性だけの差分を戻した: {reverted_eol}")

        # 4. ja-shoot のフックと CMake のブロック
        git("add", "-A", cwd=tree)
        for path in git("diff", "--cached", "--name-only", "--diff-filter=AM", cwd=tree).stdout.splitlines():
            f = tree / path
            if f.suffix not in (".cpp", ".hpp", ".h", ".txt", ".cmake") and f.name != "CMakeLists.txt":
                continue
            try:
                text = f.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            new, n1 = strip_shoot_hooks(text, path)
            n2 = 0
            if f.name == "CMakeLists.txt":
                new, n2 = strip_cmake_blocks(new)
            if n1 or n2:
                f.write_text(new, encoding="utf-8", newline="\n")
                info(f"{path}: ja-shoot 等のブロックを {n1 + n2} 個除いた")

        # 空行だけの差分になったファイルを戻す
        git("add", "-A", cwd=tree)
        for line in git("diff", "--cached", "--numstat", "--diff-filter=M", cwd=tree).stdout.splitlines():
            added, deleted, path = line.split("\t", 2)
            if added == "-":
                continue  # バイナリ
            if git("diff", "--cached", "--quiet", "-w", "--ignore-blank-lines", "--", path,
                   cwd=tree, check=False).returncode == 0:
                git("restore", "--staged", "--worktree", "--", path, cwd=tree)
        git("add", "-A", cwd=tree)

        # 5. 確認
        leftovers = git("grep", "-n", "-E", "OPENMW_JA_SHOOT|JaShoot|dumpJa|instanceJa", "--",
                        "*.cpp", "*.hpp", "*.h", "*CMakeLists.txt", "*.cmake", cwd=tree, check=False).stdout.strip()
        if leftovers:
            sys.exit("ERROR: ja-shoot の痕跡が残っている:\n" + leftovers)
        stat = git("diff", "--cached", "--shortstat", cwd=tree).stdout.strip()
        info(f"差分: {stat}")

        args.out.mkdir(parents=True, exist_ok=True)
        new_patch = git_bytes("diff", "--cached", "--binary", cwd=tree)
        out_patch = args.out / "ja-locale.patch"
        old_patch = out_patch.read_bytes() if out_patch.exists() else None

        check_dir = work / "check"
        git("worktree", "add", "-q", "--detach", str(check_dir), base, cwd=args.upstream)
        tmp_patch = work / "ja-locale.patch"
        tmp_patch.write_bytes(new_patch)
        git("apply", "--check", "--whitespace=nowarn", str(tmp_patch), cwd=check_dir)
        info("クリーンなベースに当たることを確認")

        if old_patch == new_patch:
            info(f"{out_patch} は前の版と同じ（変更なし）")
        else:
            if old_patch is not None:
                old_files = set(re.findall(rb"^diff --git a/(\S+)", old_patch, flags=re.M))
                new_files = set(re.findall(rb"^diff --git a/(\S+)", new_patch, flags=re.M))
                for f in sorted(new_files - old_files):
                    print(f"  + {f.decode(errors='replace')}")
                for f in sorted(old_files - new_files):
                    print(f"  - {f.decode(errors='replace')}")
                print(f"  ファイル数 {len(old_files)} -> {len(new_files)}")
            out_patch.write_bytes(new_patch)
            info(f"書き出し: {out_patch}")

        # 6. MyGUI
        build_mygui_patch(tree, args.out / "mygui-cjk.patch", ROOT / "work" / "mygui-cache")
    finally:
        if not args.keep:
            for d in (work / "tree", work / "check"):
                if d.exists():
                    git("worktree", "remove", "--force", str(d), cwd=args.upstream, check=False)
        if args.keep:
            info(f"一時ディレクトリを残した: {work}")
        else:
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
