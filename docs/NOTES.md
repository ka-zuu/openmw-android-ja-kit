# 技術メモ

手順は [AGENTS.md](../AGENTS.md) を見てください。ここには、なぜその作業が要るのかという背景と、これまでに見つかった問題をまとめています。

## ベースバージョン
- 日本語フォーク `0.51.0-ja.20261120` の `RELEASE.json` に書かれたベースは `08ccb933`（`openmw-0.51.0-7-g08ccb9335502-dirty`）。ただ、このコミットは本家に存在しない（作者の手元のコミット）。そのため、比較の基準は **`openmw-0.51.0` タグ（f4bec414）** にしている。
- Android ポート（Andiweli/OpenMW-Android）のエンジンも f4bec414。だから、同じ基準のパッチがそのまま当たる。
- 本家の `openmw-51` ブランチのうち、タグより後のコミットは `Fix build with GCC17` の 1 件だけ（パッチには含めていない）。

## 日本語化パッチの作り方（`scripts/extract_ja_patch.py`）
1. `RELEASE.json` からベースのタグを決め、本家のクローン（`upstream/`）に、そのタグの一時 worktree を作る
2. ZIP の中身を上書きし、改行コード（CRLF）と実行ビットだけの差分を本家の版に戻す（0.51.0-ja.20261120 では 142 件）
3. 次のものを除く
   - **撮影ビルド（ja-shoot）**: `shoot*ja.*`、`files/ja-shoot*`、各所の `BEGIN: ja-shoot` ブロック、`globalmap`/`localmap` の dump 機能（GLES に無い `glGetTexImage` を使う）
     - `#ifdef OPENMW_JA_SHOOT … #else X #endif` のブロックは、X（通常ビルドの側）を残す。`engine.cpp` のメインループの `dt` の計算がこの形になっている
   - **開発・配布用**: `*.bak-*`、`japort_*.py`、監査用の cmake、テスト、UI 作業用の lua、`README_JA.txt`、`RELEASE.json` など
   - **Windows 専用**: `.github/workflows`、`*.bat`、`*.ps1`、MSVC 用の補正
4. クリーンなベースに当たることを確かめてから、`generated/ja-locale.patch` を書き出す（バイナリを含むので `git apply` で当てる）
5. フォークの `scripts/MyGUI.patch` 相当の処理を、MyGUI 3.4.3 に当てる。その差分を `generated/mygui-cjk.patch` として書き出す

## パッチの中身（145 ファイル）
フォークの中身は「0.51.0 + **OpenMWCH（中国語フォーク）の CJK 基盤** + 日本語向けの改変」。`[openmw-ja-port-*]` の印が無い変更の多くは OpenMWCH から来た CJK 基盤で、日本語向けの改変はこれを前提にしている。そのため、こちらも含めている。

| 分類 | 主なファイル |
| --- | --- |
| 会話のハイパーリンク・ロケール（中核） | `mwdialogue/keywordsearch.*`（`@#`、`@表示=トピック#` 記法）、`dialoguemanagerimp.*`、`mwgui/dialogue.cpp`、`components/translation/*`（`.cel` の訳名と原名の照合、ピンイン比較）、`mwdialogue/filter.cpp`、`mwscript/cellextensions.cpp`、`components/toutf8/*`（`utf8`/`gbk`）、`misc/strings/algorithm.hpp` |
| 文字組み・フォント | `mwgui/bookpage*`（CJK の折り返しと行頭禁則）、`fontscalepolicyja`、`formatting.cpp`、`fontloader.cpp`、`files/data/fonts/`（Kosugi + `ja_JP.omwfont`。中国語用の LXGW WenKai 9MB も入っている） |
| UI | `dateformatja`、`effectstringja`、`journalindex`（五十音順の索引）、`l10n/*/ja.yaml`、`journal_japanese_yomi.tsv`、`japanese_fallback_overrides.tsv`、`pinyin.txt` |
| IME | `components/sdlutil/{sdlinputwrapper.cpp,imecompositionja.*}`、`mwgui/imepreeditja.*`、`mwinput/keyboardmanager.*` |
| その他 | `components/bsa/zipfile.*`（ZIP 形式の BSA。**minizip が要る**）、`mwstate/character.cpp`（セーブフォルダ名にマルチバイト文字を許す）、`controls.use` の型、Qt のランチャーとウィザード（Android ではビルドしない） |

## Android ポートへの変更（`patches/android-port.patch`）
| ファイル | 変更 |
| --- | --- |
| `buildscripts/CMakeLists.txt` | mygui の `PATCH_COMMAND`、minizip の ExternalProject、`OPENMW_PATCH` に JA の 3 行、openmw の `DEPENDS` に minizip |
| `buildscripts/patches/openmw-ja/minizip/CMakeLists.txt` | zlib 1.3.1 の contrib/minizip を静的ライブラリにして、`minizip::minizip` を提供する |
| `buildscripts/patches/openmw051-final/apply-android-release-shader-sync.py` | 作者のリリース APK にだけ入っているシェーダーの改変（下記） |
| `buildscripts/build.sh` | 辞書 2 つを `resources/` に、`japanese_fallback_overrides.tsv` を `openmw/` に置く。`user-data=` の重複を除く |
| `buildscripts/include/version.sh` | x86_64 の `FFMPEG_CPU` を `intel` から `x86-64` に変える（NDK r26 の clang は `-march=intel` を受け付けない） |
| `app/build.gradle` | `abiFilters` を `-Pabis=`（既定は `arm64-v8a`）で切り替えられるようにする |
| `app/.../MainActivity.kt`、`GameInstaller.kt`、`res/xml/gs_advanced.xml`、`strings.xml` | ランチャーの言語に「Japanese (utf8)」を加えて既定にする。utf8 のときは日本語の fallback を足す |

### `android-ja-runtime.patch`（フォークのコードを Android で動かすための修正）
| ファイル | 理由 |
| --- | --- |
| `apps/openmw/engine.cpp` | 辞書はカレントディレクトリから読まれる。Android のプロセスは `/` で起動するので、`setResourceDir` で resources に `chdir` する |
| `components/bsa/zipfile.hpp` | NDK r26 の libc++ には `year_month_day` と `clock_cast` が無い。`timegm` で代わりにする。`<fstream>` などの include も足す |
| `components/debug/systemlocaleja.cpp` | `<initializer_list>` の include を足す |

### minizip
`ioapi.h` は、自分で `__USE_FILE_OFFSET64` を定義する。そのため bionic（API 21）では、`fseeko`/`ftello` の宣言が消えてしまう。そこで `USE_FILE32API` を指定して、`fseek`/`ftell` を使う（arm64 では long が 64 ビットなので問題ない）。

### MyGUI
フォークは `OPENMW_USE_SYSTEM_MYGUI` を OFF にして、FetchContent でパッチを当てる方式に変えている。一方、Android ポートは MyGUI を別にビルドしている。そこで、そちらの `PATCH_COMMAND` で `mygui-cjk.patch` を当てる。

### 作者のリリースにだけ入っているもの
- **シェーダーの改変**: 作者はランチャー（`MainActivity.kt`）に、`OPENMW_ANDROID_051_LOCALMAP_OBJECT_FOG_BYPASS_V1` を検査する処理だけをコミットした。シェーダー側の改変はコミットしていない。そのため、リポジトリからビルドすると「OpenMW runtime assets are missing from this APK」で起動が止まる。水面の `WATER_PROJECTIVE_SCREEN_COORDS` も同じ状況。`apply-android-release-shader-sync.py` は、リリース APK のシェーダーとの差分を当てる（すでに当たっていれば何もしない）。
- **omwfx（ポストエフェクト 5 本）**: ランチャーは、起動時に `assets/android_omwfx/*.omwfx` をコピーする。ところが `assets` は `.gitignore` の対象で、リポジトリに無い。そのため `scripts/fetch_omwfx.sh` で、リリース APK から取り出している。
- **`verifyOpenMwPayload`**: 作者がビルドした `libopenmw.so` の SHA-256 などを検査する Gradle タスク。自分でビルドするときは必ず外す。

## ビルド環境で見つかった問題
- **Ubuntu 22.04 では落ちる**: ld が古く、`-Wl,--undefined-version` のせいで LuaJIT のホストツールのビルドに失敗する。そのため 24.04 を使っている。
- **debug 署名がビルドごとに変わる**: Java の `user.home` は、コンテナ内の使い捨ての場所になる。そのため Gradle が毎回新しい `debug.keystore` を作っていた。`docker/run.sh` で `ANDROID_USER_HOME` と `-Duser.home` を `cache/home` に向けて直した。
- **ExternalProject はパッチを当て直さない**: パッチの中身が変わっても、展開済みのソースはそのまま使われる。`setup.sh` は、パッチが変わったら `openmw-prefix`（と `mygui-prefix`）を退避する。
- **ccache**: `build.sh` は `--ccache` を付けたときだけ ccache を使う。キャッシュは `cache/ccache` に置き、上限は 20GB（`docker/run.sh`）。

## エミュレータで見つかった問題
- arm64 版も ARM 変換（libndk_translation）で起動はする。しかし ESM を読み込んだ直後に、`libndk_translation_proxy_libGLESv2.so` の中で null の関数を呼んで SIGSEGV になる（swiftshader、swangle、guest のどれでも同じ）。OpenMW の問題ではない。
- 起動直後はシステム UI が重く（ANR）、タップが失われる。そのため `start` は、起動が終わってから `EMU_SETTLE` 秒（既定 60）待つ。
- ゲーム内では、`input tap` はエンジンに届かない。`input mouse tap` はカーソルが動くだけになる。決定には Enter キーを使う。
- アンインストールすると、`/sdcard/Android/data/com.ast.openmw/files/OpenMW` が旧 UID の持ち物のまま残る。そのため、入れ直した APK が `openmw.cfg` を書けなくなる（EACCES）。
- Mods 画面の状態は SQLite（`databases/ModsDatabase`）に入っている。`docker/emu.sh mods` は、`run-as` でこれを直接書き換えている。
