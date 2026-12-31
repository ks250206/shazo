---
title: モデル定義と検証
description: Kind・Column・Table・Listing・Join によるスキーマ定義と、コード生成前の検証ルールを説明します。
---

Shazo では、テーブル構造と読み取り用の一覧クエリを通常の Shiki の値として記述します。定義に不整合がある場合は、コード生成や SQL 発行の前に `Err(String)` として検出されます。

## スカラー型（`Kind`）と NULL 対応

列の型は `shazo.Kind` 列挙型で指定します。対応する Shiki の型は次のとおりです。

| `shazo.Kind` | 生成される Shiki 型 | 主な用途 |
| --- | --- | --- |
| `Kind.Whole` | `Int` | 主キー、整数値、UNIX タイムスタンプなど |
| `Kind.Real` | `F64` | 浮動小数点数 |
| `Kind.Str` | `String` | 文字列、UUID テキストなど |
| `Kind.Flag` | `Bool` | 真偽値 |
| `Kind.Blob` | `Array[Int]` | バイト列 |

列は `shazo.column(name, kind)` で作成します。既定では `NOT NULL`（`nullable: false`）になり、`.optional()` を連鎖させると `nullable: true` となって Shiki 側では `Option[T]`（`None` が SQL の `NULL`）に写像されます。

```shiki
let id = shazo.column("id", shazo.Kind.Whole)                  // Int
let note = shazo.column("note", shazo.Kind.Str).optional()     // Option[String]
let score = shazo.column("score", shazo.Kind.Real).optional()  // Option[F64]
let data = shazo.column("data", shazo.Kind.Blob)               // Array[Int]
```

## テーブル定義（`Table`）

`shazo.Table` は **NULL を許さない単一の主キー**（`key`）と、**1 列以上の更新可能な列**（`fields`）で構成します。

```shiki
let equipment = shazo.Table {
  name: "equipment",
  row: "Equipment",
  key: shazo.column("id", shazo.Kind.Whole),
  fields: [
    shazo.column("name", shazo.Kind.Str),
  ],
}

let bookings = shazo.Table {
  name: "bookings",
  row: "Booking",
  key: shazo.column("id", shazo.Kind.Whole),
  fields: [
    shazo.column("equipment_id", shazo.Kind.Whole),
    shazo.column("starts_at", shazo.Kind.Whole),
    shazo.column("note", shazo.Kind.Str).optional(),
  ],
}
```

| フィールド | 型 | 説明 |
| --- | --- | --- |
| `name` | `String` | SQL のテーブル名、および生成される CRUD 関数・ステートメントの接頭辞 |
| `row` | `String` | 生成されるレコード構造体の型名 |
| `key` | `Column` | 主キー列（`nullable: false` が必須） |
| `fields` | `Array[Column]` | 主キー以外の列（1 列以上が必須） |

`Table` には次の補助メソッドがあります。

- `t.columns() -> Array[Column]`: `[t.key]` の後ろに `t.fields` を連結した全列を返します。
- `t.lookup(name: String) -> Result[Column, String]`: 名前で列を検索します。見つからない場合は `Err` を返します。
- `t.check() -> Result[Unit, String]`: テーブル名・型名・主キー制約・列名の重複を検証します。

## 一覧クエリと内部結合（`Listing` / `Join`）

`shazo.Listing` は、次の要素を備えた名前付き読み取りモデルを定義します。

- **任意の 1 列による等価フィルタ**: 実行時に `Some(v)` を渡すと絞り込み、`None` を渡すと全件を対象にします。
- **安定したページネーション**: 指定した `order` 列の昇順 / 降順に加え、`order` が主キーと異なる場合は自動で主キー昇順（`a."<key>" ASC`）のタイブレークを付与し、`LIMIT` / `OFFSET` で取得します。
- **任意の 1 テーブル内部結合（`Join`）**: 外部キーで別テーブルの主キーに `INNER JOIN` し、指定した 1 列を明示的な別名（`alias`）でレコードに追加します。

```shiki
let schedule = shazo.Listing {
  name: "schedule",
  row: "Slot",
  table: bookings,
  filter: "equipment_id",
  order: "starts_at",
  descending: true,
  join: Some(shazo.Join {
    foreign_key: "equipment_id",
    target: equipment,
    project: "name",
    alias: "equipment_name",
  }),
}
```

結合が不要な場合は `join: None` を指定します。

```shiki
let by_score = shazo.Listing {
  name: "by_score",
  row: "Ranked",
  table: devices,
  filter: "online",
  order: "score",
  descending: false,
  join: None,
}
```

`Listing.projection()` を呼ぶと、テーブル定義と結合定義を検証したうえで、結果レコードの列配列（`join` があれば `alias` 列を末尾に追加したもの）を返します。結合先から射影する列が `optional()`（`nullable: true`）であれば、生成される `alias` フィールドも自動的に `Option[T]` になります。

## 生成前の検証ルール

`Table.check`、`Listing.projection`、`crud_for`、`listing_for`、`generate_for` は、不正な定義をコード生成前に `Err(String)` で拒否します。

### 識別子の命名規則

テーブル名、型名（`row`）、列名、一覧クエリ名、結合エイリアスは、すべて `shazo.model.identifier` で検査されます。

- 空文字列は不可
- 先頭は ASCII 英字（`a`–`z` または `A`–`Z`）
- 2 文字目以降は ASCII 英数字またはアンダースコア（`_`）
- Shiki の予約語は避けてください

### テーブル制約

- `key.nullable` が `true`（主キーに `.optional()` を付けた場合）はエラー（`"primary key cannot be nullable"`）
- `fields` が空の場合はエラー（`"at least one mutable column is required"`）
- 大文字・小文字を区別しない列名重複（例: `code` と `CODE`）はエラー（`"invalid or duplicate column ..."`）

### 一覧・結合制約

- `filter` または `order` が `table` に存在しない場合はエラー
- `join.foreign_key` のスカラー型と `join.target.key` のスカラー型が一致しない場合はエラー（`"join key type mismatch"`）
- `join.project` が `join.target` に存在しない場合はエラー
- `join.alias` が `table` 側の列名と大文字・小文字を無視して衝突する場合はエラー（`"duplicate join alias"`）

### モジュール全体の重複検査

`generate` / `generate_for` は複数テーブル・複数一覧をまとめて検証し、次の衝突も拒否します。

- テーブル名の大文字・小文字を無視した重複、またはレコード型名（`row`）の重複
- 一覧クエリの `row` 名が既存のテーブルや別の一覧の `row` 名と重複
- 一覧クエリの `name` が生成済みステートメント名（例: `devices_get` や別の一覧名）と重複
