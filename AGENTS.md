# AGENTS.md — AI エージェント向けの作業手順

このファイルは、このリポジトリで作業する AI エージェント（と人）のための手順書です。上から順に読めば、ビルドと更新を進められるように書いてあります。
技術的な背景（パッチの中身、なぜその修正が要るか）は [docs/NOTES.md](docs/NOTES.md) にあります。

## 目的
非公式の日本語版 OpenMW（PC 向けフォーク、ソース ZIP で配布）と本家 OpenMW との差分を取り出します。それを Android 向け OpenMW（[Andiweli/OpenMW-Android](https://github.com/Andiweli/OpenMW-Android)）に組み込み、日本語対応の APK（arm64-v8a）をビルドします。

```
日本語フォークの ZIP ──extract_ja_patch.py──▶ generated/ja-locale.patch, mygui-cjk.patch
                                                     │
Andiweli/OpenMW-Android（決まったコミット）            ▼
   + patches/android-port.patch ──────────▶ android/OpenMW-Android（ja-locale ブランチ）
   + patches/android-ja-runtime.patch                │
                                                     ▼ docker/run.sh（Ubuntu 24.04 + NDK r26b）
                                        out/openmw-android-ja-arm64-debug.apk
```

## 必ず守ること
1. **配布しない。** APK（`out/`）、ゲームデータ、日本語化 MOD、フォークの ZIP、生成したパッチ（`generated/`）は、コミットもアップロードもしない。`.gitignore` は許可リスト方式で、これらは最初から対象外になっている。
2. **ZIP は人が用意する。** フォークの ZIP は配布ページ（https://nettoge.com/openmw-morrowind-japanese/downloads/）から手動でダウンロードする前提。エージェントはダウンロードしない。無ければ、人に置いてもらうよう頼んで待つ。
3. **キャッシュを消さない。** 依存ライブラリのビルドには数時間かかる。消してよいのは、`scripts/setup.sh` が作った `*.old-*` の退避ディレクトリ（ビルドが通った後）だけ。
   - `android/OpenMW-Android/source/buildscripts/{downloads,toolchain,build,prefix}`
   - `cache/`（Gradle、ccache、エミュレータ）
   - **`cache/home/.android/debug.keystore`**: APK の署名鍵。消すと、端末に入っている APK を上書きインストールできなくなる（アンインストールすると、ゲームの設定が消える）
4. **ホストを汚さない。** ビルドは `docker/run.sh` を通してコンテナの中で行う。ホストに NDK や SDK を入れない。
5. **作者のリポジトリにプッシュしない。** `android/OpenMW-Android` の `origin` は Andiweli のリポジトリ。`setup.sh` でプッシュ先を無効にしてある。
6. 外部から取ってきたファイル（ZIP など）を Python で扱うときは、`python3 -I` を付ける。
7. エミュレータ（`docker/emu.sh`）は、使い終わったら必ず止める（`docker/emu.sh stop`）。CPU 4 コアとメモリ 4GB を使い続けるため。

## 必要なもの
| もの | 備考 |
| --- | --- |
| x86_64 の Linux と Docker | `sudo` なしで `docker` を使えること。エミュレータを使う場合は `/dev/kvm` も要る |
| `git` `python3` `curl` `unzip` | `setup.sh` が最初に確認する |
| 空きディスク | arm64 版だけで約 20GB。x86_64 版とエミュレータも使う場合は、さらに約 25GB |
| 時間 | 初回は、4 コアで 1〜2 時間（依存ライブラリと OpenMW）。2 回目以降、OpenMW だけを作り直すなら約 30 分（ccache が効けばもっと短い） |
| フォークのソース ZIP | `openmw-source-YYYYMMDD-ja-locale-beta.zip` を、リポジトリの直下に置く |

## ファイルの構成
| パス | 中身 |
| --- | --- |
| `scripts/setup.sh` | 素材を取得し、ビルドできる状態にする。何度実行してもよい。**動作を確認したバージョン（Android ポートのコミット、omwfx のタグ）はここに書いてある** |
| `scripts/build_apk.sh` | ネイティブと APK をビルドし、`out/` にコピーする |
| `scripts/extract_ja_patch.py` | フォークの ZIP から `generated/ja-locale.patch` と `generated/mygui-cjk.patch` を作る |
| `scripts/fetch_omwfx.sh` | 作者のリリース APK から omwfx（ポストエフェクト）を取り出して置く |
| `patches/android-port.patch` | Android ポートへの変更（ビルドスクリプト、ランチャー、minizip など） |
| `patches/android-ja-runtime.patch` | 日本語フォークのコードを Android で動かすための修正 |
| `docker/Dockerfile`, `docker/run.sh` | ビルド用のコンテナ（Ubuntu 24.04、JDK 17、Android SDK 35） |
| `docker/Dockerfile.emu`, `docker/emu.sh` | 動作確認用のエミュレータ（Android 14、x86_64、画面なし） |
| `docs/NOTES.md` | 技術的な背景と、これまでに見つかった問題 |

作業中にできるもの（すべて管理対象外）: `generated/`、`upstream/`（本家 OpenMW のクローン）、`android/OpenMW-Android/`、`cache/`、`work/`、`out/`、`logs/`

---

## 手順 1: ビルド

```bash
# 0. ZIP を直下に置いてもらう（人の作業）
ls openmw-source-*-ja-locale-beta.zip

# 1. 素材を取得して、パッチを作って当てる（数分）
scripts/setup.sh

# 2. ビルド（初回は 1〜2 時間。長いので、バックグラウンドで実行してログを見るとよい）
scripts/build_apk.sh            # → out/openmw-android-ja-arm64-debug.apk
```

**成功したかの確認:**
- `setup.sh` の最後に「準備完了」と出る
- `build_apk.sh` の最後に「できた: out/openmw-android-ja-arm64-debug.apk」と出る（サイズは約 55MB）
- APK に日本語用のファイルが入っている:
  ```bash
  unzip -l out/openmw-android-ja-arm64-debug.apk | grep -E 'lib/arm64-v8a/libopenmw.so|ja_JP.omwfont|journal_japanese_yomi.tsv|japanese_fallback_overrides.tsv|l10n/Interface/ja.yaml|android_omwfx/'
  ```
  `libopenmw.so`、`ja_JP.omwfont`、辞書 2 つ、`ja.yaml`、omwfx 5 本が出ればよい。

**`setup.sh` の出力で注意して見るところ**（フォークの ZIP を新しくしたときは特に）:
- `WARNING: ... #else 側（通常ビルド）を残した` / `WARNING: ja-shoot の dump 機能として本家に戻す`: 今の ZIP（0.51.0-ja.20261120）でも出る。想定どおりの警告
- `ERROR: ...` で止まった: 「更新 B」を参照
- 「退避: …openmw-prefix → …old-…」: パッチが変わったので、OpenMW をソースの展開からやり直す。正常な動作

## 手順 2: 端末に入れる

```bash
adb install -r out/openmw-android-ja-arm64-debug.apk
```
`adb` が無ければ、APK を端末にコピーしてファイルマネージャーから入れる。

**注意:**
- パッケージ名は作者の APK と同じ `com.ast.openmw` だが、署名が違う。作者版が入っている端末では、先にアンインストールが要る（作者版の設定は消える）
- 一度入れた後は、**アンインストールせずに `install -r` で上書きする**（同じ `debug.keystore` で署名した APK なら上書きできる）

**端末での初回設定:**
1. ゲームデータ（Morrowind の `Data Files` の中身と `Morrowind.ini`）と、日本語化 MOD の `.esp` を端末に置く。例: `/sdcard/ports/Morrowind`
2. ランチャーを開き、「すべてのファイルへのアクセス」を許可する。ゲームデータの場所を設定する（「Automatic」で見つかることが多い）
3. Mods 画面で、`Morrowind.esm`、`Tribunal.esm`、`Bloodmoon.esm`、日本語化 MOD の `.esp`（例: `tes3jp_Morrowind.esp`、`tes3jp_Tribunal.esp`、`tes3jp_Bloodmoon.esp`）と、3 つの BSA を有効にする
4. Game Settings → Advanced の言語が「Japanese (utf8)」になっているか確認する（既定値はこれ。以前の設定が残っていて `win1252` のままなら、選び直す）
5. Play を押す。メインメニューが日本語（はじめから／オプション／…）になれば成功
6. 以前に別の版の APK を入れていた端末で日本語の索引や表示がおかしい場合: ランチャーでリソースをリセットする（古い resources に辞書が入っていないことがあるため）

## 手順 3（任意）: エミュレータで確認する
実機が無いときや、自動で起動を確かめたいときに使う。**arm64 版はエミュレータでは落ちる**（ARM 変換の GLES の制限）。そのため、x86_64 版を作る。

```bash
scripts/build_apk.sh x86_64            # → out/openmw-android-ja-x86_64-debug.apk（エミュレータ専用）
docker/emu.sh setup                    # 初回のみ（SDK と AVD を cache/ に作る）
EMU_DATA=/path/to/Morrowind docker/emu.sh start   # ゲームデータのフォルダを読み取り専用でマウントする
docker/emu.sh install
docker/emu.sh push-data                # ゲームデータを /sdcard/ports/Morrowind へ（約 10 分）
```
初回は、`docker/emu.sh shot` で画面を見ながら、ランチャーでデータの場所を設定する（`tap X Y` で「Automatic」を押す）。Mods 画面を一度開いてから、`docker/emu.sh mods` を実行する（本編 3 ESM + tes3jp の 3 ESP + 3 BSA を有効にする）。終わったら `docker/emu.sh stop` で止める。

以降は `docker/emu.sh smoke` で、起動 → Play → 監視 → 停止までを自動で行う。`logs/smoke-*.png` と `logs/smoke.log` が残る。
- ゲーム内のメニューは **Enter キー**（`docker/emu.sh key KEYCODE_ENTER`）で決定する。タップはエンジンに届かない
- 描画は CPU（swiftshader）なので遅い。`detected OpenGL error 'invalid value'` の警告は無視してよい

---

## 更新 A: Android ポート（Andiweli）が更新されたとき

```bash
cd android/OpenMW-Android
git fetch origin --tags
git log --oneline HEAD..origin/main                         # 何が来たか
git diff HEAD origin/main -- source/buildscripts/CMakeLists.txt | grep OPENMW_VERSION
```

- `OPENMW_VERSION` が `f4bec414…`（= openmw-0.51.0）から**変わった**場合: フォークの ZIP も同じ OpenMW バージョンでないと、パッチは当たらない。フォークが追いつくまで更新しない。
- 変わっていない場合は、取り込む:
  ```bash
  git rebase origin/main          # ja-locale ブランチ（キットの変更 1 コミット）を載せ替える
  ```
  衝突しやすい箇所と直し方:
  | ファイル | キットの変更 | 直し方 |
  | --- | --- | --- |
  | `source/buildscripts/CMakeLists.txt` | mygui の `PATCH_COMMAND` | 作者が mygui にパッチを足した → `&&` でつないで両方当てる |
  | 〃 | `OPENMW_PATCH` の末尾に JA の 3 行（shader sync、ja-locale、android-ja-runtime） | **作者の行をすべて残し、その後ろに JA の行**を置く |
  | 〃 | minizip の ExternalProject と、openmw の `DEPENDS` | 両方残す |
  | `source/buildscripts/build.sh` | resources 配置の後で辞書をコピー、`user-data=` を除く | 作者の配置処理に合わせて付け直す |
  | `source/app/...`（ランチャー） | Japanese (utf8) と fallback の追加 | 作者の変更を残して足し直す |

  作者が新しいリリース（タグ）を出していれば、`scripts/setup.sh` の `OMWFX_TAG` / `OMWFX_APK` もそのリリースに合わせる。
  作者がシェーダーの改変をコミットした場合、`apply-android-release-shader-sync.py` は「already applied」と表示して何もしない（問題ない）。

- ビルドして確かめる（`scripts/setup.sh` → `scripts/build_apk.sh`）。通ったら、キットを更新してコミットする:
  ```bash
  cd android/OpenMW-Android
  X=source/buildscripts/patches/openmw-ja
  git diff --binary origin/main ja-locale -- . ":!$X/ja-locale.patch" ":!$X/mygui-cjk.patch" ":!$X/android-ja-runtime.patch" \
      > ../../patches/android-port.patch
  cd ../..
  # scripts/setup.sh の PORT_COMMIT を origin/main のコミットに書き換える
  git add patches/android-port.patch scripts/setup.sh && git commit -m "Follow OpenMW-Android <コミット>"
  ```

## 更新 B: 日本語フォークの新しい ZIP が出たとき

```bash
# 新しい ZIP を直下に置く（古い ZIP は消すか、別の場所へ。複数あると、名前順で最後のものを使う）
scripts/setup.sh          # パッチを作り直し、前の版から増減したファイルを表示し、変わっていればソースを退避する
scripts/build_apk.sh
```

`extract_ja_patch.py` の出力で確認すること:
- **増えたファイル（`+`）**: 開発用・Windows 専用・撮影ビルド（ja-shoot）用のものが混ざっていないか。混ざっていたら、スクリプト冒頭の `EXCLUDE_ADDED` / `REVERT_MODIFIED` に足して再実行する
- **`ERROR: ja-shoot ブロックに #ifdef の外のコードがある`** など: スクリプトが想定していない形。`--keep` を付けて直接実行し、作業ツリーを見て直す
  ```bash
  python3 -I scripts/extract_ja_patch.py openmw-source-YYYYMMDD-ja-locale-beta.zip --out generated --keep
  ```
- **ベースのタグが変わった**（`RELEASE.json` の describe が `openmw-0.52.0-…` など）: Android ポートも同じ OpenMW バージョンでないと当たらない
- フォークの `docs/JAPANESE_FORK.md`（パッチに含まれる）に、新しいモジュールが増えていないか。新しい依存ライブラリや、PC 前提のファイルパス（`fopen("…")` やカレントディレクトリからの相対パス）が増えていれば、Android 向けの対応（`patches/android-ja-runtime.patch`、`build.sh` の配置）が要るかもしれない

## ビルドが失敗したとき

| 症状 | 原因と対処 |
| --- | --- |
| ネイティブビルドのパッチ適用で失敗 | `android/OpenMW-Android/source/buildscripts/build/arm64/openmw-prefix/src/openmw-stamp/openmw-patch-*.log` で、失敗したファイルを見る。作者の Android パッチと `ja-locale.patch` が同じ箇所を書き換えている。下の「パッチを直す」を参照 |
| パッチを変えたのに、ビルド結果が変わらない | ExternalProject は、パッチの中身が変わっても当て直さない。`setup.sh` が退避するはずだが、手でパッチを変えた場合は `build/<arch>/openmw-prefix`（MyGUI なら `mygui-prefix`）を `mv` で退避してからビルドする |
| コンパイルエラー | すべてのエラーを集めてから直す: `docker/run.sh bash -c 'cd android/OpenMW-Android/source/buildscripts/build/arm64 && make -k -j4 openmw'`。NDK r26 の libc++ に無い C++20 機能（`std::chrono` のカレンダー、`clock_cast`）や、include の抜けが多い。直したものは `patches/android-ja-runtime.patch` に足す |
| LuaJIT のホストツールで `--undefined-version` のエラー | ld が古い。Docker イメージは Ubuntu 24.04 であること（22.04 では落ちる） |
| x86_64 で `-march=intel` のエラー | `version.sh` の修正（`android-port.patch` に含まれる）が当たっていない |
| Gradle で `verifyOpenMwPayload` が失敗 | 作者のビルド専用の検査。`build_apk.sh` は `-x verifyOpenMwPayload` で外している。直接 Gradle を呼ぶときも付ける |
| Play で「OpenMW launch failed / android_omwfx/…」 | omwfx が無い。`scripts/fetch_omwfx.sh` を実行してから APK を作り直す |
| Play で「option 'user-data' cannot be specified more than once」 | `build.sh` の修正（`android-port.patch`）が当たっていない |
| 「Failed to prepare OpenMW launch … EACCES」 | アンインストールした後に、旧 UID の `/sdcard/Android/data/com.ast.openmw/files/OpenMW` が残っている。消す（エミュレータなら `adb root` してから） |
| 入れ直すたびに署名が変わる | `cache/home/.android/debug.keystore` が消えた／使われていない。`docker/run.sh` を通して Gradle を実行しているか確認する |

### パッチを直す（本家 → Android パッチ → JA の順に当てた作業ツリーで直す）
```bash
P=$PWD/android/OpenMW-Android/source/buildscripts/patches
git -C upstream worktree add --detach ../work/remix openmw-0.51.0
cd work/remix
patch -p1 -t -N < $P/openmw051-final/0001-ndk-r26-stringstream-compat.patch
patch -p1 -t -N < $P/openmw051-final/0002-static-osg-link.patch
for s in $P/openmw051-final/apply-*.py; do python3 -I $s .; done   # 順番は CMakeLists.txt の OPENMW_PATCH に合わせる
git add -A && git commit -qm android
git apply --3way $P/openmw-ja/ja-locale.patch                     # 衝突箇所を直す
```
衝突の原因が JA 側なら、フォークの変更の意図（日本語のハイパーリンク、ロケール処理）を壊さないように `ja-locale.patch` の当て方を直す（`extract_ja_patch.py` の除外・置換規則を変える）。Android 側の事情なら、`patches/android-ja-runtime.patch` を直す。

---

## 既知の制限・まだ確認していないこと
- 実機で確認済み: 起動と日本語表示（2026-12-06）。**まだ確認していない**: 会話のトピックリンクを使うこと、ジャーナルの五十音索引、ソフトキーボードからの日本語入力（IME の変換中表示）、Tamriel Rebuilt などの大型 MOD
- 致命的エラーのダイアログは、`LANG` などの環境変数で日本語にするかを判定している。Android では英語になる（実害なし）
- APK には中国語用のフォント（9MB）と `pinyin.txt` も入る（フォークの構成のまま）
- APK 名の `debug` は署名の種類のこと。ネイティブコードは release ビルド
