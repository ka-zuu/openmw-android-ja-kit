# openmw-android-ja-kit

非公式の日本語版 OpenMW（PC 向けのフォーク）を、Android 向けの OpenMW に組み込んで、**日本語版の Android APK（arm64-v8a）を自分でビルドする**ための道具です。

できあがる APK では、次の機能が動きます。
- 日本語の会話トピックリンク（`@#` 記法）の解析
- 日本語のフォント・折り返し・行頭禁則
- ジャーナルの五十音索引
- 日本語の UI

『The Elder Scrolls III: Morrowind』を、日本語化 MOD と一緒に Android 端末で遊ぶことを目指しています。

> **これは非公式の個人プロジェクトです。** OpenMW 本家、Android ポートの作者（Andiweli）、日本語フォークの作者とは関係ありません。不具合をそれぞれの作者に報告しないでください。

## このリポジトリに入っているもの・入っていないもの

| 入っている | 入っていない（各自で入手する） |
| --- | --- |
| ビルド用の Docker 環境とスクリプト | 日本語フォークのソース ZIP（[配布ページ](https://nettoge.com/openmw-morrowind-japanese/downloads/)から手動でダウンロード） |
| Android ポートへの変更（`patches/android-port.patch`） | Android ポート本体（[Andiweli/OpenMW-Android](https://github.com/Andiweli/OpenMW-Android) から自動で取得） |
| Android で動かすための修正（`patches/android-ja-runtime.patch`） | ポストエフェクト用シェーダー（Andiweli のリリース APK から自動で取得） |
| ドキュメント | ゲームデータ（Morrowind）、日本語化 MOD、ビルドした APK |

日本語化パッチは、ダウンロードした ZIP からビルドのたびに作ります（`scripts/extract_ja_patch.py`）。このリポジトリには入っていません。

## 必要なもの
- x86_64 の Linux と Docker（`sudo` なしで `docker` を使えること）
- `git`、`python3`、`curl`、`unzip`
- 空きディスク 50GB 以上（arm64 版だけなら約 20GB）
- 時間: 初回のビルドは、4 コアで 1〜2 時間
- 遊ぶには: Morrowind のゲームデータと、日本語化 MOD（どちらも正規の入手先から）

## 使い方

```bash
git clone https://github.com/ka-zuu/openmw-android-ja-kit.git && cd openmw-android-ja-kit
# 配布ページから openmw-source-YYYYMMDD-ja-locale-beta.zip をダウンロードして、ここに置く
scripts/setup.sh          # 素材を取得して、パッチを作って当てる
scripts/build_apk.sh      # → out/openmw-android-ja-arm64-debug.apk
```

端末へのインストールとゲームの設定、更新の取り込み、トラブルの対処は [AGENTS.md](AGENTS.md) に書いてあります。

## AI エージェントに任せる場合
[AGENTS.md](AGENTS.md) には、ビルドと更新の手順が AI エージェント向けにまとめてあります。Claude Code、Codex CLI などをこのフォルダで起動して、次のように頼んでください。

> AGENTS.md に従って、日本語版の APK をビルドしてください。

ZIP のダウンロードだけは、人が行ってください（配布ページから手動で入手する前提です）。

## ライセンスと配布
- このリポジトリ（スクリプト、パッチ、ドキュメント）は **GPLv3** です（[LICENSE](LICENSE)）。パッチの当て先である OpenMW と Android ポートが GPLv3 のためです。
- **ビルドした APK は、自分で使うだけにしてください。** APK には、Andiweli のシェーダー、日本語フォークのデータ、フォントなどが入ります。誰かに配ると、それぞれのライセンスに従う義務（GPL のソース提供など）を負うことになります。
- ゲームデータと日本語化 MOD は、それぞれの配布元の規約に従ってください。日本語化 MOD の再配布は禁止されています。

## 動作確認の状況（2026-12-06）
- 日本語フォーク `0.51.0-ja.20261120`、Android ポート `4ef8fef`（OpenMW 0.51.0）の組み合わせで確認しました
- 実機（arm64）: 起動と日本語表示を確認しました
- エミュレータ（x86_64）: New Game から、囚人船での日本語の会話まで確認しました
- まだ確認していないこと: 会話のトピックリンクを使うこと、ジャーナルの五十音索引、ソフトキーボードでの日本語入力
