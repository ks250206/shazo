# 変更履歴

0.x の間は、公開 API を互換性なく変更することがあります。

## 0.2.0

### 追加

- PostgreSQL 向けの SQL、ポリシー、マイグレーションの生成。`generate_for`、`crud_for`、`listing_for`、`migration_sql_for`、`postgres_policy_json` を追加し、既存の関数は従来どおり SQLite 用の結果を返します ([#6](https://github.com/ks250206/shazo/pull/6))
- `scripts/migrate.sh` が `postgresql://` の URL に対応 ([#6](https://github.com/ks250206/shazo/pull/6))

### 変更

- 予約例の michi を 0.2.0（`2603e85`）に更新

## 0.1.0

最初のリリースです。

### 追加

- 列定義からレコード、型付きの操作関数、`std.db` 用の名前付き SQL を生成する SQLite マッピング ([#2](https://github.com/ks250206/shazo/pull/2))
- 履歴と SHA-256 を照合する番号付きマイグレーションと、失敗時にロールバックする `shazo.transaction` ([#2](https://github.com/ks250206/shazo/pull/2))
- michi.dispatch の認可と SQLite トランザクションを組み合わせた予約例 ([#4](https://github.com/ks250206/shazo/pull/4))

### 変更

- 対応する Shiki CLI を v0.14.1 に更新
- MIT ライセンスを明記
