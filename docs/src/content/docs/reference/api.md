---
title: API リファレンス
description: Shazo 0.2.0 の公開型・関数・メソッドおよび付属スクリプトの完全なリファレンスです。
---

このリファレンスは Shazo `0.2.0`（Shiki Edition 2026）の `src/*.shiki` および `scripts/*.sh` に定義されたすべての公開項目を網羅しています。

ほとんどの型と関数は `src/lib.shiki` からルートパッケージ `shazo` へ再エクスポートされているため、`import shazo` だけで `shazo.<名前>` として参照できます。`scalar` と `identifier` は `shazo.model` サブモジュールから利用します。

---

## トランザクション（`shazo` / `src/lib.shiki`）

### `shazo.transaction`

```shiki
pub async fn transaction[T](
  database: String,
  work: async fn(DbTransaction) -> Result[T, db.DbError] effects { Async, Database },
) -> Result[T, db.DbError] effects { Async, Database }
```

ポリシー JSON で定義した接続名 `database` に対して `Db.begin` でトランザクションを開始し、`work(tx)` を実行します。

- `work(tx)` が `Ok(value)` を返した場合、`Db.commit(tx)` を実行して `Ok(value)` を返します。
- `work(tx)` が `Err(err)` を返した場合、`Db.rollback(tx)` を実行したうえで、ロールバック自体の成否に関わらず元の `Err(err)` を返します。

---

## モデル定義（`shazo.model` / `src/model.shiki`）

`Kind`、`Column`、`Table`、`Join`、`Listing`、`column` は `shazo` ルートから再エクスポートされます。

### `Kind`

マッピングでサポートするスカラー列型です。

```shiki
pub enum Kind {
  Whole,
  Real,
  Str,
  Flag,
  Blob,
}
```

| バリアント | `scalar(kind)` の戻り値（Shiki 型） |
| --- | --- |
| `Kind.Whole` | `"Int"` |
| `Kind.Real` | `"F64"` |
| `Kind.Str` | `"String"` |
| `Kind.Flag` | `"Bool"` |
| `Kind.Blob` | `"Array[Int]"` |

### `Column` / `column`

```shiki
pub struct Column {
  pub name: String,
  pub kind: Kind,
  pub nullable: Bool,
}

pub fn column(name: String, kind: Kind) -> Column
```

`column(name, kind)` は `nullable: false` の `Column` を生成します。

#### `Column` のメソッド

- `pub fn optional(self: Self) -> Column`: `nullable: true` に変更した新しい `Column` を返します。生成されるレコード型では `Option[T]` になります。

### `Table`

単一の NOT NULL 主キーと、1 列以上の更新可能列からなるテーブル定義です。

```shiki
pub struct Table {
  pub name: String,
  pub row: String,
  pub key: Column,
  pub fields: Array[Column],
}
```

#### `Table` のメソッド

- `pub fn columns(self: Self) -> Array[Column]`: `[self.key]` と `self.fields` を連結した全列を返します。
- `pub fn lookup(self: Self, name: String) -> Result[Column, String]`: 全列から `name` に完全一致する列を探します。存在しない場合は `Err("unknown column <table>.<name>")` を返します。
- `pub fn check(self: Self) -> Result[Unit, String]`: テーブル名・型名の識別子規則、主キーの非 NULL 制約、`fields` が 1 列以上であること、および大文字・小文字を区別しない列名重複がないことを検証します。

### `Join`

外部キーによる `INNER JOIN` と、結合先テーブルから 1 列を別名で射影する定義です。

```shiki
pub struct Join {
  pub foreign_key: String,
  pub target: Table,
  pub project: String,
  pub alias: String,
}
```

### `Listing`

任意の 1 列等価フィルタ、安定したページネーション、および任意の 1 テーブル内部結合を持つ読み取りモデル定義です。

```shiki
pub struct Listing {
  pub name: String,
  pub table: Table,
  pub filter: String,
  pub order: String,
  pub descending: Bool,
  pub join: Option[Join],
  pub row: String,
}
```

#### `Listing` のメソッド

- `pub fn projection(self: Self) -> Result[Array[Column], String]`: 一覧名・型名・元テーブル・`filter` / `order` 列・結合キー型一致・射影列・エイリアス重複を検証し、結果レコードの列配列を返します。

### `shazo.model.scalar`（サブモジュール公開）

```shiki
pub fn scalar(kind: Kind) -> String
```

`Kind` に対応する Shiki の型名文字列（`"Int"`, `"F64"`, `"String"`, `"Bool"`, `"Array[Int]"`）を返します。ルートには再エクスポートされないため、`import shazo.model` で参照します。

### `shazo.model.identifier`（サブモジュール公開）

```shiki
pub fn identifier(s: String) -> Bool
```

`s` が非空で、ASCII 英字で始まり、残りの文字が ASCII 英数字または `_` のみで構成されているかを判定します。ルートには再エクスポートされないため、`import shazo.model` で参照します。

---

## コード生成（`shazo.generate` / `src/generate.shiki`）

すべて `shazo` ルートから再エクスポートされます。

### `Bindings`

```shiki
pub struct Bindings {
  pub source: String,
  pub statements: Array[(String, String)],
}
```

- `source`: 生成された Shiki モジュールソースコード（`import std.db`、各レコード型、CRUD 関数、一覧関数を含む）
- `statements`: `(ステートメント名, SQL 文字列)` のタプル配列

### `generate`

```shiki
pub fn generate(
  tables: Array[Table],
  listings: Array[Listing],
) -> Result[Bindings, String]
```

`generate_for(Dialect.Sqlite, tables, listings)` のショートカットです。

### `generate_for`

```shiki
pub fn generate_for(
  dialect: Dialect,
  tables: Array[Table],
  listings: Array[Listing],
) -> Result[Bindings, String]
```

指定した `dialect` 向けの `Bindings` を生成します。生成される `source` は方言によらず同一であり、`statements` のみ方言に応じて変化します。テーブル名（大文字・小文字無視）、レコード型名、ステートメント名の重複はエラーを返します。

---

## SQL 方言・ポリシー・バッチ生成（`shazo.dialect` / `src/dialect.shiki`）

すべて `shazo` ルートから再エクスポートされます。

### `Dialect`

```shiki
pub enum Dialect {
  Sqlite,
  Postgres,
}
```

### `Password`

PostgreSQL 接続パスワードの読み取り元を指定します。秘密値そのものはポリシーに出力されません。

```shiki
pub enum Password {
  PasswordFile(String),
  PasswordEnv(String),
}
```

### `Tls`

PostgreSQL 接続の TLS 証明書検証設定です。`ca_der` が `None` の場合、ホストは Web PKI ルート CA で検証します。

```shiki
pub struct Tls {
  pub name: String,
  pub ca_der: Option[Array[Int]],
}
```

### `Server`

PostgreSQL サーバ接続情報です。`address` は数値の IP アドレスとポートの組で、ループバック以外では `tls: Some(...)` が必要です。

```shiki
pub struct Server {
  pub address: String,
  pub user: String,
  pub database: String,
  pub password: Password,
  pub tls: Option[Tls],
}
```

### `crud` / `crud_for`

```shiki
pub fn crud(t: Table) -> Result[Array[(String, String)], String]
pub fn crud_for(dialect: Dialect, t: Table) -> Result[Array[(String, String)], String]
```

テーブル `t` を検証し、4 つの名前付き CRUD SQL（`<table>_insert`、`<table>_get`、`<table>_update`、`<table>_delete`）を返します。`crud` は `Dialect.Sqlite` を使用します。

### `listing` / `listing_for`

```shiki
pub fn listing(q: Listing) -> Result[String, String]
pub fn listing_for(dialect: Dialect, q: Listing) -> Result[String, String]
```

一覧定義 `q` を検証し、`SELECT ... FROM ... WHERE (...) ORDER BY ... LIMIT ... OFFSET ...` の SQL 文字列を返します。`listing` は `Dialect.Sqlite` を使用します。

### `policy_json`

```shiki
pub fn policy_json(
  database: String,
  file: String,
  statements: Array[(String, String)],
) -> String
```

SQLite 用の `std.db` ランタイムポリシー JSON を生成します。`driver: "sqlite"`、`path: file`、`read_only: false`、および `statements` を含みます。

### `postgres_policy_json`

```shiki
pub fn postgres_policy_json(
  database: String,
  server: Server,
  statements: Array[(String, String)],
) -> String
```

PostgreSQL 用の `std.db` ランタイムポリシー JSON を生成します。`statements` は `generate_for(Dialect.Postgres, ...)` で生成したものを渡してください。

### `migration_sql` / `migration_sql_for`

```shiki
pub fn migration_sql(todo: Array[Migration]) -> Result[String, String]
pub fn migration_sql_for(dialect: Dialect, todo: Array[Migration]) -> Result[String, String]
```

未適用マイグレーション配列から、トランザクション制御と `shazo_history` への SHA-256 履歴記録を含む実行用 SQL バッチを生成します。末尾には適用件数を返す `SELECT <todo.len()>;` を含みます。`sqlite3 -bail` または `psql -v ON_ERROR_STOP=1` で実行してください。`migration_sql` は `Dialect.Sqlite` を使用します。

---

## マイグレーション（`shazo.migration` / `src/migration.shiki`）

すべて `shazo` ルートから再エクスポートされます。

### `Migration`

```shiki
pub struct Migration {
  pub version: Int,
  pub name: String,
  pub sql: String,
}
```

### `Applied`

`shazo_history` から読み込んだ適用済み履歴の 1 レコードです。

```shiki
pub struct Applied {
  pub version: Int,
  pub name: String,
  pub checksum: String,
}
```

### `pending`

```shiki
pub fn pending(
  plan: Array[Migration],
  history: Array[Applied],
) -> Result[Array[Migration], String]
```

`history` が `plan` の先頭プレフィックスとバージョン・名前・SHA-256 チェックサムのすべてで完全一致することを検証し、残りの未適用 `Migration` 配列を返します。不整合や不正なバージョン・空の名前 / SQL がある場合は `Err(String)` を返します。

---

## 付属スクリプト（`scripts/`）

| スクリプト | 書式 | 役割 |
| --- | --- | --- |
| `scripts/generate.sh` | `scripts/generate.sh [OUT_DIR] [DIALECT]` | `examples/schema` を実行し、`$OUT_DIR/policy.json`（または `policy.<DIALECT>.json`）と `$OUT_DIR/src/models.shiki` を出力して `shiki fmt` で整形。既定値は `examples/booking` と `sqlite`。 |
| `scripts/migrate.sh` | `scripts/migrate.sh <DB> pending\|up [VERSION]` | `<DB>` が `postgres://` / `postgresql://` なら `psql`、それ以外なら `sqlite3` を自動選択。履歴を読み込んで `examples/schema` で照合し、`pending` 一覧表示または `up` 適用（任意の上限バージョン付き）を実行。 |
| `scripts/check.sh` | `scripts/check.sh` | 整形・型チェック・lint・単体テスト・生成物差分・一時 SQLite DB での予約サンプルおよび DDL ロールバック検証を一括実行。 |
| `scripts/check-postgres.sh` | `SHAZO_PG_PASSWORD=... scripts/check-postgres.sh` | 空の使い捨て PostgreSQL DB（`postgresql://shazo@127.0.0.1:5432/shazo`）に対し、生成物差分・マイグレーション・予約サンプル・`conflict` スキーマでの DDL ロールバックを検証。 |
