# 変更履歴

0.x の間は、公開 API を互換性なく変更することがあります。

## 未リリース

最初のリリース 0.1.0 に含める変更です。

### 追加

- 列定義からレコード、型付きの操作関数、`std.db` 用の名前付き SQL を生成する SQLite マッピング ([#2](https://github.com/ks250206/shazo/pull/2))
- 履歴と SHA-256 を照合する番号付きマイグレーションと、失敗時にロールバックする `shazo.transaction` ([#2](https://github.com/ks250206/shazo/pull/2))
- michi.dispatch の認可と SQLite トランザクションを組み合わせた予約例 ([#4](https://github.com/ks250206/shazo/pull/4))

### 変更

- 対応する Shiki CLI を v0.14.1 に更新
- MIT ライセンスを明記
