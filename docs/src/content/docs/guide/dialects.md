---
title: SQLite と PostgreSQL
description: Dialect による方言切り替え、SQL と NULL 並び順の差異吸収、postgres_policy_json の認証・TLS 設定、および結合テストの実行方法を解説します。
---

Shazo では、テーブル定義（`Table` / `Listing`）、生成される Shiki モジュール（`models.shiki`）、および `shazo.transaction` を使うアプリケーションコードが **SQLite と PostgreSQL で完全に共通** です。

変わるのは生成される SQL 文とポリシー JSON だけであり、すべての SQL 方言差は `src/dialect.shiki` に集約されています。

```shiki
let lite = shazo.generate([equipment, bookings], [schedule])?
let pg = shazo.generate_for(shazo.Dialect.Postgres, [equipment, bookings], [schedule])?
assert pg.source == lite.source
```

## 方言による出力の違い

`shazo.Dialect.Sqlite` と `shazo.Dialect.Postgres` の差異は次のとおりです。

| 項目 | `Dialect.Sqlite` | `Dialect.Postgres` |
| --- | --- | --- |
| プレースホルダー | `?1`, `?2`, ... | `$1`, `$2`, ... |
| `Listing` の `WHERE` 条件 | `(?1 IS NULL OR a."col" = ?1)` | `(a."col" = $1 OR $1 IS NULL)` |
| NULL 許容列の `ORDER BY` | そのまま（SQLite は NULL 最小） | 昇順で `NULLS FIRST`、降順で `NULLS LAST` を付与 |
| NOT NULL 列の `ORDER BY` | そのまま | `NULLS ...` は付与しない |
| マイグレーション先頭 | `PRAGMA foreign_keys = ON;`<br>`BEGIN IMMEDIATE;` | `BEGIN;` |
| `shazo_history` 定義 | `INTEGER` / `TEXT DEFAULT CURRENT_TIMESTAMP` | `BIGINT` / `TIMESTAMPTZ DEFAULT now()` |

### `Listing` における PostgreSQL 向け配慮

1. **型なしの `NULL` パラメータ推論**: PostgreSQL では `($1 IS NULL OR a."col" = $1)` ではなく `(a."col" = $1 OR $1 IS NULL)` の順で比較を先に出力し、フィルタに `None` を渡したときでも列の型から `$1` の型を推論できるようにしています。
2. **NULL の並び順統一**: SQLite は NULL をすべての値より小さいものとして並べます。PostgreSQL の既定は NULL 最大ですが、Shazo は並び順の列が `.optional()`（`nullable: true`）のときに自動で `NULLS FIRST`（昇順）または `NULLS LAST`（降順）を付け、両データベースで同じ並び順になるよう揃えています。なお、文字列の並び順自体はデータベースの照合順序に従います。
3. **安定したタイブレーク**: `order` が主キー列と異なる場合、両方言とも末尾に `, a."<key>" ASC` を追加します。

## PostgreSQL における列型の推奨

マイグレーション SQL は対象データベースの方言に合わせて記述します。PostgreSQL では `INTEGER` が 32 ビット整数であるため、64 ビットの Shiki `Int` と整合するよう以下の対応を推奨します。

| `shazo.Kind` | Shiki 型 | PostgreSQL 推奨 SQL 型 |
| --- | --- | --- |
| `Kind.Whole` | `Int` | `BIGINT` |
| `Kind.Real` | `F64` | `DOUBLE PRECISION` |
| `Kind.Str` | `String` | `TEXT`（`UUID` などの列にも利用可能） |
| `Kind.Flag` | `Bool` | `BOOLEAN` |
| `Kind.Blob` | `Array[Int]` | `BYTEA` |

## PostgreSQL ポリシーの生成（`postgres_policy_json`）

PostgreSQL 用の実行ポリシーは `shazo.Server`、`shazo.Password`、`shazo.Tls` を組み立てて `shazo.postgres_policy_json` で生成します。

```shiki
let bundle = shazo.generate_for(shazo.Dialect.Postgres, tables, listings)?
let server = shazo.Server {
  address: "192.0.2.5:5432",
  user: "app",
  database: "ledger",
  password: shazo.Password.PasswordFile("secrets/pg-password"),
  tls: Some(shazo.Tls {
    name: "db.example",
    ca_der: None,
  }),
}
println(shazo.postgres_policy_json("app", server, bundle.statements))
```

### 接続設定のポイント

- **`address`**: 数値の IP アドレスとポート番号の組（例: `"192.0.2.5:5432"`、ローカルなら `"127.0.0.1:5432"`）を指定します。
- **`password`**: パスワードの実体はポリシー JSON に一切書き込みません。次のいずれかで読み取り元だけを指定します。
  - `shazo.Password.PasswordFile(path)` → JSON の `"password_file"`
  - `shazo.Password.PasswordEnv(name)` → JSON の `"password_env"`
- **`tls`**:
  - リモート接続では `Some(shazo.Tls { name, ca_der })` が必要です。`tls: None` がホストに許可されるのはループバックアドレス（`127.0.0.1` 等）に接続するときだけです。
  - `ca_der: None` の場合、ホストは公開 CA（Web PKI ルート）でサーバ証明書を検証します。
  - プライベート CA を使う場合は DER 形式のバイト配列を `ca_der: Some([...])` で渡します。

## 予約サンプルを PostgreSQL で試す

PostgreSQL 16 で検証済みです。ローカルに空のデータベース `shazo` とロール `shazo` を用意し、次のように実行します。

```sh
export SHAZO_PG_PASSWORD=...  # shazo ロールのパスワード
export PGPASSWORD=$SHAZO_PG_PASSWORD
scripts/migrate.sh postgresql://shazo@127.0.0.1:5432/shazo up
shiki run examples/booking --locked --policy examples/booking/policy.postgres.json
```

`examples/booking/policy.postgres.json` は `examples/schema/src/main.shiki` の `server()`（`127.0.0.1:5432`、`user: "shazo"`、`database: "shazo"`、`PasswordEnv("SHAZO_PG_PASSWORD")`、`tls: None`）に合わせて生成されています。

## 検証スクリプトとテスト

### SQLite・単体テスト一式（`scripts/check.sh`）

CI と同じ一連の検証をローカルで実行できます。

```sh
scripts/check.sh
```

`scripts/check.sh` は次の項目を順番に確認します。

1. `.`、`examples/schema`、`examples/booking` に対する `shiki fmt --check`・`shiki check`・`shiki lint`
2. `shiki test`（`tests/mapping.shiki` の単体テスト: 型マッピング、事前検証エラー、結合チェック、履歴照合、SQLite / PostgreSQL 出力比較）
3. `scripts/generate.sh "$tmp"` の出力と `examples/booking/src/models.shiki`・`examples/booking/policy.json` の差分検査
4. 一時 SQLite DB を使った段階的マイグレーション、既存行の保持と NULL 往復、再適用（0 件）、予約サンプル出力（`examples/booking/expected.txt` との一致）、`michi.dispatch` の認可拒否・成功・ロールバック検証
5. 競合テーブルがある一時 DB で 2 番目の DDL を失敗させ、1 番目のテーブルと `shazo_history` の両方がロールバックされることの確認

### PostgreSQL 結合テスト（`scripts/check-postgres.sh`）

空の使い捨てデータベース `postgresql://shazo@127.0.0.1:5432/shazo` に対して同じ結合検証を実行します。

```sh
export SHAZO_PG_PASSWORD=...
scripts/check-postgres.sh
```

安全のため、`scripts/check-postgres.sh` は開始前に `pg_class` を検査し、既にユーザーオブジェクトが存在するデータベースでは何も変更せずエラー終了します。空の DB であることを確認したうえで、生成物差分チェック、マイグレーション、予約サンプル実行、および `conflict` スキーマでの DDL ロールバック検証を行います。
