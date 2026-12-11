# Reference schemas

Every DriftShield implementation must define these schemas exactly as described, then pass every
case in [`cases.json`](./cases.json). Field order matters: fields are resolved and listed in the
order shown. "Required" means the field has neither `optional` nor `default`.

The TypeScript definitions live in
[`packages/core/test/reference-schemas.ts`](../packages/core/test/reference-schemas.ts).

## User

An object named `User`.

| Field          | Type                               | Options                                           |
| -------------- | ---------------------------------- | ------------------------------------------------- |
| `id`           | int                                | required                                          |
| `emailAddress` | string                             | required, aliases `["mail"]`                      |
| `displayName`  | string                             | optional                                          |
| `age`          | int                                | optional, nullable                                |
| `role`         | enum `admin`, `editor`, `viewer`   | optional, default `"viewer"`, fallback `"viewer"` |
| `active`       | boolean                            | optional, default `true`                          |
| `tags`         | array of string                    | optional                                          |
| `createdAt`    | date                               | optional                                          |
| `address`      | object named `Address` (see below) | optional                                          |

### Address (nested in User)

An object named `Address`.

| Field     | Type   | Options                       |
| --------- | ------ | ----------------------------- |
| `city`    | string | required                      |
| `zip`     | string | required                      |
| `country` | string | default `"US"` (not optional) |

## Order

An object named `Order`.

| Field      | Type                                           | Options               |
| ---------- | ---------------------------------------------- | --------------------- |
| `id`       | string                                         | required              |
| `userId`   | int                                            | required              |
| `status`   | enum `pending`, `paid`, `shipped`, `cancelled` | required, no fallback |
| `total`    | number                                         | required              |
| `items`    | array of `OrderItem`                           | required              |
| `placedAt` | date                                           | required              |
| `note`     | string                                         | optional, nullable    |

### OrderItem (array item in Order)

An object named `OrderItem`.

| Field   | Type   | Options                    |
| ------- | ------ | -------------------------- |
| `sku`   | string | required                   |
| `qty`   | int    | default `1` (not optional) |
| `price` | number | required                   |

## Settings

An object named `Settings`.

| Field       | Type                                 | Options      |
| ----------- | ------------------------------------ | ------------ |
| `version`   | literal `2` (a number)               | required     |
| `flags`     | record of boolean                    | default `{}` |
| `threshold` | union of [number, string] (in order) | required     |
| `matrix`    | array of (array of int)              | optional     |
| `meta`      | any                                  | optional     |

## Rules the cases depend on

These refine the shared spec where it leaves a choice open. Implementations must follow them.

1. **Missing field.** With a default: use the default, and record `defaulted` unless the field
   is also `optional`. Optional with no default: leave the key out of `data`, no issue.
   Otherwise: record `missing`, set `ok` to false, use the typed empty value.
2. **Invalid value.** Always record `invalid`. Then use the default, else leave it out if
   optional, else use the typed empty value and set `ok` to false. In `report-only` mode the
   raw value is kept instead (and `ok` still becomes false for required fields).
3. **Typed empty values.** string `""`, number/int `0`, boolean `false`, date the Unix epoch
   (`1970-01-01T00:00:00.000Z`), enum its fallback or else its first value, literal its value,
   array `[]`, record `{}`, union the empty value of its first member, any/custom `null`.
   Object: every field's own empty value (defaults applied, optional fields left out), so nested
   reads never fail. A field's `default` always wins, then `optional` (undefined), then
   `nullable` (`null`).
4. **null.** Accepted when `nullable` (and always by `any`). Otherwise, for an array with
   coercion on and no default it becomes `[]` with a `coerced` issue; in every other case it is
   an invalid value.
5. **Enum fallback.** An unknown value with a fallback records `invalid` but does not set `ok`
   to false. A case-insensitive match records `coerced`.
6. **Dates.** ISO-8601 strings (`YYYY-MM-DD`, optionally `THH:mm`, `:ss`, `.fraction` and a
   zone `Z` or `±HH:mm`) are the native form and record no issue. No zone means UTC. Impossible
   calendar dates are invalid. Epoch numbers record `coerced`: values above `1e11` are
   milliseconds, the rest are seconds.
7. **Union.** Try every member in order with coercion turned off; the first that parses with no
   `invalid` or `missing` issue wins. If none does, repeat with coercion on. Issues from the
   winning attempt are kept; issues from failed attempts are discarded.
8. **Ambiguity.** When several raw keys match at the same resolution step, the first in object
   key order wins and both the step's issue (`aliased`, `normalized` or `runtime_alias`) and
   `ambiguous` are recorded. Raw keys that exactly equal another declared field's name are
   never taken by alias, normalised or runtime-alias matching.
9. **Runtime aliases** are looked up by `"<object name>.<field>"` and only for named objects.
10. **Output data.** Dates are compared as ISO-8601 UTC strings with milliseconds. Keys whose
    value is undefined are absent.
