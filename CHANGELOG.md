# Changelog for radNullableTypes
Home repo: https://github.com/radprogrammer/radNullableTypes

---

## v0.1.9.0
- Add `radNullable.Rtti` bridge test suite (27 tests, 52 total) covering the Variant / TValue / JSON compile-time and runtime RTTI layers.
[#4](https://github.com/radprogrammer/radNullableTypes/issues/4)
- Fix: `TNullableRtti.Inspect` now recognizes managed-record nullables (`tkMRecord`). The runtime RTTI layer previously rejected every `TNullable<T>` because it gated on `tkRecord` only. Verified on Delphi 10.4 through 12.
[#5](https://github.com/radprogrammer/radNullableTypes/issues/5)
- Fix: `TNullableRtti.JSONToValue` now parses ISO `TDate`/`TTime` strings correctly (previously used `TFormatSettings.Invariant`, whose `/` separator rejected ISO dates).
[#6](https://github.com/radprogrammer/radNullableTypes/issues/6)

## v0.1.8.0
- Add core `TNullable<T>` DUnitX test suite (23 tests) covering design invariants I-1 and I-3..I-8: Initialize/null state, implicit-in/explicit-out conversions, symmetric comparison operators, .NET null equality and total ordering, `Clear` releasing managed references, and `TNullableComparer<T>` as a dictionary key.
[#3](https://github.com/radprogrammer/radNullableTypes/issues/3)

## 0.1.0 - Unreleased
