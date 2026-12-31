<p align="left">
  <img alt="Logo for radNullableTypes from RADProgrammer" src="assets/brand/radnullabletypes-logo.svg" width="420">
</p>

---
[![Delphi](https://img.shields.io/badge/delphi-red)](https://www.embarcadero.com/products/delphi)
[![Supported](https://img.shields.io/badge/tested_on-10.4%20%7C%2011%20%7C%2012%20%7C%2013-E62431)](CHANGELOG.md)
[![Tests](assets/test/test-badge.svg)](assets/test/test-summary.md)
[![Coverage](assets/coverage/coverage-badge.svg)](assets/coverage/CodeCoverage_Summary.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![RAD Programmer](https://img.shields.io/badge/org-radprogrammer-red)](https://github.com/radprogrammer)



### radNullableTypes

Focused, dependency-light nullable and tri-state value types for Delphi.

- **`TNullable<T>`** -- a two-state value: **null** or **value**. The Delphi
  equivalent of .NET `Nullable<T>`.
- **`TTriState<T>`** -- a three-state value: **Unset** (absent) / **Null** /
  **Value**. For serialization surfaces that must distinguish "field omitted"
  from "field explicitly null" -- JSON Merge Patch and cloud update-to-clear
  (PATCH) semantics.

The core unit (`radNullable`) depends only on `System.SysUtils` and
`System.Generics.Defaults` in its interface, plus `System.TypInfo` and
`System.Math` in its implementation -- four leaf RTL units, none of which pull
in anything heavier. Variant / `TValue` / JSON conversions live in a separate
companion unit (`radNullable.Rtti`) so that merely declaring a nullable field
does not drag `System.Rtti`, `System.Variants` and `System.JSON` into the unit
doing the declaring.

## Requirements

Delphi **10.4 Sydney** (`CompilerVersion` 34.0) or later. This is a hard floor,
enforced with a `{$MESSAGE FATAL}`. It is required for the custom managed-record
`Initialize` operator, which is what guarantees a freshly declared local reads as
null (or Unset) rather than as stack garbage. Pure RTL -- no platform-specific
code.

## Installation

Add the `source` directory to your project's search path and use the units:

```pascal
uses
  radNullable,        // TNullable<T>, TTriState<T>, TNullableComparer<T>, NullValue
  radNullable.Rtti;   // Optional for TNullableRtti -- Variant / TValue / JSON conversions
```

## TNullable&lt;T&gt;

A value that may or may not be present. Conversions are **implicit in, explicit
out**: a bare value (or the `NullValue` sentinel) lifts into a nullable
automatically, but unwrapping back to `T` is explicit -- so a null cannot escape
into ordinary code unnoticed.

```pascal
uses
  radNullable;

var
  Age: TNullable<Integer>;
begin
  // A freshly declared nullable starts null -- guaranteed, not stack garbage.
  Assert(Age.IsNull);

  Age := 42;                        // implicit lift from a value
  if Age.HasValue then
    Writeln(Age.Value);             // 42

  Age := NullValue;                 // back to null via the sentinel
  Writeln(Age.ValueOrDefault(-1));  // -1  (lenient access, never raises)

  Age := 7;
  Writeln(Integer(Age));            // 7   -- explicit unwrap
  // Integer(TNullable<Integer>.Null) would raise ENullableValueMissing
end;
```

Lenient access that never raises:

```pascal
var
  V: Integer;
begin
  if Age.TryGetValue(V) then ...    // False + Default(T) when null
  V := Age.ValueOrDefault;          // Default(T) when null
  V := Age.ValueOrDefault(99);      // your own fallback
  Age.Clear;                        // discard any value, back to null
end;
```

### Equality and ordering

Semantics match .NET `Nullable<T>`, **not** SQL three-valued logic: `null = null`
is **True**, and ordering is a **total** order in which null sorts **below** every
value (`Null < AnyValue` is True, not Unknown). This makes a nullable usable as a
dictionary key or a sort key.

If you are coming from C#, note **which** .NET behaviour this is. .NET has two, and they
disagree: the ordering here mirrors
[`Nullable.Compare`](https://learn.microsoft.com/en-us/dotnet/api/system.nullable.compare),
which treats null as less than any value. C#'s
[lifted relational operators](https://learn.microsoft.com/en-us/dotnet/csharp/language-reference/operators/comparison-operators#lifted-operators)
do something different -- `<`, `<=`, `>` and `>=` all return **false** when either operand
is null. So `B < A` with a null `B` is `true` here and `false` in C#. This library follows
`Nullable.Compare` deliberately, because a type that cannot order its own null values is
useless as a sort key.

**NaN** is defined rather than inherited. For `Single`, `Double`, `Extended` and aliases
of them, a NaN equals a NaN, all NaNs hash alike, and NaN is the lowest value -- ordered
below every number and above only null. This follows .NET, where `Double.Equals` reports
two NaNs equal while `==` does not, and for the same reason: a nullable that cannot find
its own NaN key, or that crashes when sorting a list containing one, is not usable in the
collections this type exists to serve. `Currency` is fixed-point and has no NaN, so it is
unaffected.

```pascal
var
  A, B: TNullable<Integer>;
begin
  A := 5;
  B := NullValue;

  if A = 5 then ...                 // TNullable vs bare T
  if B = NullValue then ...         // TNullable vs the sentinel
  if B < A then ...                 // True: null sorts below every value
  // A.Equals(B), A.CompareTo(B), A.GetHashCode are also available
end;
```

Using a nullable as a dictionary key requires the supplied comparer -- the stock
record comparer falls back to a byte-wise compare, which is wrong for any `T` with
managed fields (e.g. `string`). Instead of constructing one at the call site, reach
for a **ready-made, cached comparer** (the .NET `EqualityComparer<T?>.Default`
parity):

```pascal
uses
  System.Generics.Collections, radNullable;

var
  Dict: TDictionary<TNullable<string>, Integer>;
  Sorted: TList<TNullable<Integer>>;
begin
  // Cached singletons on the generic -- repeated calls return the same instance:
  Dict := TDictionary<TNullable<string>, Integer>.Create(
    TNullableComparer<string>.DefaultEquality);
  try
    Dict.Add('alpha', 1);
    Dict.Add(NullValue, 0);   // null is a perfectly good key
  finally
    Dict.Free;
  end;

  // Ordering (null sorts below every value) for sorted collections:
  Sorted := TList<TNullable<Integer>>.Create(
    TNullableComparer<Integer>.DefaultOrdering);
  try
    Sorted.Add(7);
    Sorted.Add(NullValue);
    Sorted.Sort;              // null sorts first
  finally
    Sorted.Free;
  end;
end;
```

The comparers themselves are shared, cached singletons released at unit finalization --
you never own or free one. The collection is yours, as always.

For the scalar types there are named equality-comparer accessors mirroring the alias
set -- `NullableStringComparer`, `NullableBooleanComparer`, `NullableIntegerComparer`,
`NullableInt64Comparer`, `NullableSingleComparer`, `NullableDoubleComparer`,
`NullableCurrencyComparer`, `NullableDateComparer`, `NullableTimeComparer`,
`NullableDateTimeComparer`, `NullableGuidComparer` -- each returning the shared
`DefaultEquality` for its type:

```pascal
Dict := TDictionary<TNullableString, Integer>.Create(NullableStringComparer);
// ... then free Dict as above -- the comparer is shared and is not yours to free
```

(`TNullableComparer<T>.Create` still works if you want a fresh, independent instance.)

### Named aliases

Shorthand aliases are declared for the common instantiations (a named type can be
easier to register with a serializer than an open generic):
`TNullableString`, `TNullableBoolean`, `TNullableInteger`, `TNullableInt64`,
`TNullableSingle`, `TNullableDouble`, `TNullableCurrency`, `TNullableDate`,
`TNullableTime`, `TNullableDateTime`, `TNullableGuid`, plus the extended Boolean types
`TNullableByteBool`, `TNullableWordBool` and `TNullableLongBool`.

Those last three compare the way the bare value does: `ByteBool`, `WordBool` and
`LongBool` treat **any** non-zero value as true, and the nullable honours that in
equality, ordering and hashing -- so a `BOOL` of `1` from a Windows API equals a `True`
built by the compiler, which is all-bits-set. Plain `Boolean` is deliberately not
normalised this way, because its declared range is `0..1`.

## TTriState&lt;T&gt;

Three states -- **Unset** (absent) / **Null** / **Value** -- for the case a
two-state nullable cannot express: telling "the field was omitted" apart from
"the field was explicitly set to null". This is exactly what JSON Merge Patch and
cloud update-to-clear endpoints need, where `null` means "clear this attribute"
and *absent* means "leave it unchanged".

`TTriState<T>` **composes** `TNullable<T>` (a presence flag plus a nested
nullable) rather than widening it -- `TNullable<T>` stays the single source of
truth for null-vs-value. Wire mapping, with the zero/`Initialize` state being
`Unset`:

| State | How you set it              | Wire result       |
|-------|-----------------------------|-------------------|
| Unset | default / `.Clear` / `.Unset` | omit the property |
| Null  | `:= NullValue`              | `"field": null`   |
| Value | `:= someValue`              | `"field": value`  |

```pascal
uses
  radNullable;

var
  Nickname: TTriState<string>;
begin
  Assert(Nickname.IsUnset);              // default: absent -> serializer omits it

  Nickname := 'Ace';                     // Value  -> "nickname": "Ace"
  Nickname := NullValue;                 // Null   -> "nickname": null (clear it)
  Nickname := TTriState<string>.Unset;   // Unset  -> omitted (leave unchanged)

  if Nickname.IsUnset then
    // not part of the payload
  else if Nickname.IsNull then
    // explicitly null
  else
    Writeln(Nickname.Value);             // present with a value

  // IsSet is True for both Null and Value (i.e. "participates in the payload").
  // Value raises ENullableValueMissing when Unset or Null; ValueOrDefault does not.
  // Nickname.Nullable exposes the composed two-state view.
end;
```

`TTriState` is deliberately **not** the default -- most fields only need
omit-or-value, which two-state `TNullable<T>` handles. Utilize `TTriState<T>`
when the API genuinely distinguishes `absent` from `null`. NOTE: the same alias set
exists and is kept in step with the nullable one (`TTriStateString`,
`TTriStateInteger`, ... through to `TTriStateLongBool`).

## Serialization (radNullable.Rtti)

The optional `radNullable.Rtti` unit provides `TNullableRtti` for Variant / `TValue` / JSON conversions in two layers.

**Compile-time** helpers, for call sites that know `T`. Every returned
`TJSONValue` is owned by the caller:

```pascal
uses
  System.JSON, radNullable, radNullable.Rtti;

var
  Age: TNullable<Integer>;
  J: TJSONValue;
begin
  Age := 42;

  J := TNullableRtti.ToJSON<Integer>(Age);     // TJSONNull when null
  try
    // You own J, so every read of it belongs inside this block.
    Age := TNullableRtti.FromJSON<Integer>(J); // nil / TJSONNull -> null
  finally
    J.Free;
  end;
end;
```

Also available: `ToVariant` / `FromVariant` / `TryFromVariant`,
`ToValue` / `FromValue`, and `AsString` (dates render as ISO 8601).

**Runtime** helpers, for an RTTI-driven serializer walking a DTO's fields, which
sees a `TNullable<T>` or `TTriState<T>` only as a `PTypeInfo`. The tri-state pair
gives you the whole omit / null / value contract:

```pascal
// Serializing a TTriState field (AInfo: PTypeInfo, AInstance: Pointer):
if TNullableRtti.TriStateToJSON(AInfo, AInstance, J) then
  // Present: emit "name": J -- TJSONNull for Null, the encoded value for Value.
  // AddPair TAKES OWNERSHIP of J, so there is deliberately no Free here: adding a
  // `finally J.Free` would leave the parent holding a dangling reference and free
  // it a second time when the parent is destroyed.
  aParentObject.AddPair('name', J)
else
  // Unset: J is nil -- OMIT the property entirely (leave it out of the object).
  ;

// When nothing takes ownership, J is yours and you must free it:
if TNullableRtti.TriStateToJSON(AInfo, AInstance, J) then
  try
    Writeln(J.ToJSON);
  finally
    J.Free;
  end;

// Deserializing back:
//   TriStateFromJSON(AInfo, AInstance, nil)        -> Unset (property absent)
//   TriStateFromJSON(AInfo, AInstance, aJsonNull)  -> Null
//   TriStateFromJSON(AInfo, AInstance, aJsonValue) -> Value
```

Recognition (`IsNullable` / `IsTriState`), inner-type discovery
(`GetValueType` / `GetTriStateValueType`), per-instance access, and the
scalar `ValueToJSON` / `JSONToValue` mapping are all exposed. `DateTimesAreUTC`
(default True) controls `TDateTime` encoding.

Note on absent-vs-null: two-state `ToJSON` emits `TJSONNull` for a null nullable
-- it has no "omit" state, so a two-state serializer decides omission by testing
`HasValue` itself. Only `TTriState` carries the third state that lets the
serializer choose omit vs null per instance.

Using this from your own serializer: if you already have a JSON encoder with its
own attributes (custom enum wire names, numeric/date policies, ...), consume only
the presence/extraction helpers -- `IsNullable` / `IsTriState`, `Presence` /
`InstanceHasValue`, `GetValueType` / `GetTriStateValueType`, and
`TryGetInstanceValue` / `TryGetTriStateValue` -- and encode the inner value
yourself so your own attribute handling applies. The `ToJSON` / `TriStateToJSON`
convenience encoders bake in this unit's own scalar encoding and are meant as a
fallback for callers that have no serializer of their own.

## Design invariants

The rules that must hold across the whole library -- the 10.4 floor, .NET (not
SQL) null semantics, implicit-in/explicit-out conversions, the RTTI field-exposure
directive the bridge depends on, and why absent-ness lives in a distinct type
rather than a widened nullable -- are documented in
[`docs/dev-note--design-invariants.md`](docs/dev-note--design-invariants.md).


## Tests

The DUnitX suite lives under `test/` (`radNullable.Tests.dproj`) and needs the
[DUnitX fork](https://github.com/radprogrammer/Fork_DUnitX) on your library path. The
current pass count is on the [test badge](assets/test/test-summary.md) at the top of this
page. There is also a runnable console demo under
[`projects/NullableDemo`](projects/NullableDemo/README.md), which the release gate builds and
RUNS on every supported version rather than merely compiling.

Pass the `CI` define when building headless, so the TestInsight runner is not activated.
With the RAD Studio environment set up (`rsvars.bat`), from **cmd.exe**:

```
msbuild test\radNullable.Tests.dproj /t:Build /p:Platform=Win64 /p:Config=Debug /p:DCC_Define="DEBUG;CI"
```

From **PowerShell**, single-quote the whole switch so the inner quotes survive:

```
msbuild test\radNullable.Tests.dproj /t:Build /p:Platform=Win64 /p:Config=Debug '/p:DCC_Define="DEBUG;CI"'
```

Two things about that argument are easy to get wrong, and both were measured rather than
assumed. The value must stay quoted when MSBuild sees it, or MSBuild splits on the `;`
and rejects `CI` as a switch (`MSB1006`) -- which is why PowerShell needs the outer single
quotes. And the configuration's own define has to be restated: a command-line `/p:` sets a
*global* property that overrides the project's `<DCC_Define>DEBUG;$(DCC_Define)</DCC_Define>`
outright, so `$(DCC_Define)` does not expand to the config's defines. Writing
`/p:DCC_Define="$(DCC_Define);CI"` reaches the compiler as `-D$;CI` -- a junk `$` symbol,
with `DEBUG` lost. Use `RELEASE;CI` for a Release build.

---

<div align="center">
<a href="https://www.embarcadero.com/products/delphi" target="_blank">
  <img src="https://img.shields.io/badge/Built_for-Delphi_10.4%2B-E62431?style=for-the-badge"
       alt="Built for Delphi 10.4 and later" />
</a>
</div>