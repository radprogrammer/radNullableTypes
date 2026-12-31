# Changelog for radNullableTypes
Home repo: https://github.com/radprogrammer/radNullableTypes

---

## v0.7.77.0
- Infra: the release gate now runs its own pipeline, `delphici-release.json`, instead of the dev loop's `delphici-test.json`. Formatting is **checked** rather than rewritten, so a release can no longer test one tree and ship another -- the dev config formats `source/` in place, *after* the clean-tree precondition, while the archive is built with `git archive` from the tag. And the suite is built and run on **all four supported Delphi versions on both platforms**, ten builds and ten test runs, rather than the single Win64 Debug combination the dev loop covers.
- A second file was needed rather than a flag, and that was measured: a pipeline entry's own keys are merged *after* the command-line layer, so the dev config's `"check": false` beats `-FormatCheck $true`. Confirmed by perturbing a source file's formatting and running the dev config with the flag set -- the file was reformatted and the pipeline still reported success. The release config refuses it and stops before the build step.
- The release pipeline also builds **Release** as well as Debug on the installed toolchain, which nothing covered before: only the dproj's Debug configuration sets `DCC_RangeChecking`, `DCC_IntegerOverflowCheck` and `DCC_Optimize=false`, so 13 Florence's optimiser and unchecked arithmetic had never been exercised -- for a library whose recent work is entirely integer range behaviour. The three portable toolchains stay Debug-only, deliberately: under DCC the configuration only adds a define, and neither `DEBUG` nor `RELEASE` is referenced anywhere in `source/` or `test/`, so those six runs were *already* the unchecked-arithmetic case.
- Exactly one test job writes the test badge and summary -- the combination the README advertises -- and the other nine gate only; ten jobs writing one badge path would be last-wins. JSON has no comments, so decisions like that are recorded in a `_notes` block in the config itself.
- Worth knowing before extending this: a relative output or search path anchors **differently per engine** -- to the project directory under MSBuild, to the caller's working directory under DCCBuild. The latter is documented and deliberate, being the counterpart to DCCBuild running the compiler from the project folder so a project author's own relative `in` / `{$I}` / `{$R}` references resolve. The release config uses absolute paths plus one explicit prefix so it depends on neither rule.
- `.gitignore` blanket-ignores `*.json`, `*.bat`, `*.md` and `*.txt`; every tracked file matching those is tracked because it predates the rule, not because the rule permits it. Both new files therefore needed explicit negations, or `git add -A` would have skipped them with a clean `git status` hiding it.
- This is item 1 of [#37](https://github.com/radprogrammer/radNullableTypes/issues/37) only -- the badge-freshness check still ignores the test badge, and `-WhatIf` still fetches tags and runs the pipeline -- and [#35](https://github.com/radprogrammer/radNullableTypes/issues/35) keeps its remaining scope. Neither ticket is closed.

## v0.7.76.0
- **Behaviour change, decided rather than discovered:** a TYPED empty value is now a value, not a null. Invariant I-15's guards tested `TValue.IsEmpty`, which is True for a nil dynamic array, a nil object reference and a nil interface -- all *present* values -- so a present empty `TBytes` came back **null** from its own `ToValue` / `FromValue` round trip, and on the tri-state path became an explicit `null`, which on a PATCH surface means "clear this attribute". The discriminator is now `TypeInfo = nil`, so only the untyped `TValue.Empty` means null. I-15 is revised with the decision and its reasoning; `FromValue<T>`, `SetInstanceValue` and `MakeNullable` all moved together so the layers cannot disagree.
- The ticket offered documenting the loss as the cheaper option. It was declined: "absent" and "empty" are different facts, the `TValue` boundary is capable of carrying both because `TValue.Empty` is the only shape with no type at all, and a library built to keep null and value apart should not concede that it cannot in the one layer a serializer actually talks to.
- Correction to the ticket, measured: **an empty `string` was never affected.** `GetIsEmpty` answers by type kind and the string kinds fall through to False, so `TValue.From<string>('')` was always a value -- as were `Integer` 0, `Double` 0, `Boolean` False and a zeroed `TGUID`. The affected set is exactly the nil-reference kinds plus a zero-length dynamic array. The string case is now asserted anyway, so nobody goes looking for a defect that was not there.
- Caught while implementing, and worse than the defect being fixed: `TValue.TryCast` and `TryAsType` take an `EmptyAsAnyType` flag that **defaults to True**, under which an empty source converts successfully to a zeroed value of *any* target type. Letting a typed empty past the guard without turning that off meant a nil `TBytes` stored into a `TNullable<Integer>` as 0 with `HasValue` set -- and `SetInstanceValue` overwriting a destination holding 42 with that 0. Measured by flipping the flag back, and pinned by its own test.
- The `TValue.Empty` guarantee is unchanged in both layers, and none of the tests that pinned it needed adjusting -- every one of them uses the untyped `TValue.Empty`, which is precisely the shape the new discriminator still catches.
[#32](https://github.com/radprogrammer/radNullableTypes/issues/32)

## v0.7.75.0
- Fix: an unquoted JSON number is no longer accepted where a quoted value is required. On Delphi 10.4, 11 and 12, `TJSONNumber` **descends from** `TJSONString`, so `StringText`'s `is TJSONString` gate was True for a number and every quoted-value branch -- `TDateTime`, `TDate`, `TTime`, non-Boolean enums and `TGUID` -- silently handed a number's token text to the parser. That was accepted bad wire data, not a misleading error message: an unquoted `13` decoded into a `TTime` as **13:00:00** on those three versions, and was refused only on 13 Florence, where the two classes are unrelated. `TJSONNumber` is now excluded explicitly rather than by relying on the hierarchy.
- The whole `System.JSON` hierarchy was measured on all four versions and both platforms rather than spot-checked, because the acceptance criterion was that no *other* kind test carries the same assumption. This is the only cross-kind inheritance in the set: `TJSONTrue` and `TJSONFalse` descend from `TJSONBool` everywhere, which is correct and is what the Boolean branch wants, and nothing descends from `TJSONNull`, `TJSONObject` or `TJSONArray`. `NumericText` already tested `TJSONNumber` first, which is why the quoted-number tolerance was never affected -- and it still accepts one, asserted alongside the new refusal so the asymmetry is recorded in one place.
- **The full test matrix is green for the first time: 127 of 127 on all four versions and both platforms.** This was the last of the eight-combination failures.
- Worth knowing for anyone testing this area: the new test is **invisible on 13**. With the fix reverted, 13 Florence passes all 127 while 10.4 fails two -- so a suite run only on the latest toolchain proves nothing here, which is the third ticket in a row for which that has been true (see [#35](https://github.com/radprogrammer/radNullableTypes/issues/35)).
[#27](https://github.com/radprogrammer/radNullableTypes/issues/27)

## v0.7.74.0
- Fix: a declared integer subrange whose maximum sits above `High(Integer)` is now encoded as the value it holds. `ValueToJSON` read a `tkInteger` through `TValue.AsInt64`, which special-cases `Int64`, `UInt64` and `Cardinal` by exact type identity and falls through to the signed long field for every other type -- so a declared `0..3000000000` holding its maximum was written out as `-1294967296`. Plain `Cardinal` was always correct, which is exactly what hid this. It now reads through `AsOrdinal`, which honours the source's own `OrdType`.
- This was the encode half of the defect v0.7.73.0 fixed on the decode side, and the two had just started disagreeing: the decoder learned to *accept* 3000000000 into that type, and the encoder then wrote it back as a negative number -- so a round trip through this unit raised rather than returning a wrong value, while the JSON on the wire was still a number the field could never hold. Both ends of a Cardinal-width subrange now survive the round trip, as do plain `Cardinal`, a signed subrange, and every other storage width.
- The accessor swap is deliberately narrowed to integer-kind sources, which is what keeps it safe rather than merely correct: `AsOrdinal` accepts chars and enums where `AsInt64` refuses them, so reading through it unconditionally would have started encoding a `Char`, an enum or a `Boolean` paired with an integer type as a plain number instead of raising. Four assertions pin that refusal; verified by removing the guard and watching them fail.
- The `tkInt64` branch needed no change, and that was measured rather than assumed -- an `Int64` subrange matches neither identity test and comes back exact through the conversion path. Both a `0..10000000000` and a `-10000000000..-5000000000` are now covered so it stays that way.
[#44](https://github.com/radprogrammer/radNullableTypes/issues/44)

## v0.7.73.0
- Fix: a narrowing integer conversion is now refused instead of silently storing the low bytes. `TValue.TryCast` / `TryAsType` report a narrowing ordinal cast as a **success**, so an `Int64` 2147483648 landed in a `TNullable<Integer>` as -2147483648 and an `Integer` 256 became a `Byte` 0 -- with `HasValue` set, and nothing for a caller to catch. Every path is affected and every path is fixed: `SetInstanceValue` (and `MakeNullable` / `SetTriStateValue` through it), `FromValue<T>`, `FromVariant<T>` / `TryFromVariant<T>`, `FromJSON<T>` and `JSONToValue`. The `Try` form returns False with a null output; the rest raise `ENullableConversion` naming the value and the target.
- Fix: a declared subrange is now checked against its **declared** bounds rather than its storage width. v0.7.x's earlier guard read `OrdType`, so a `1..12` was checked against -128..127 and accepted 13. The limits now come from the declared `Min`/`Max`, reinterpreted per `OrdType` so `Cardinal`'s maximum no longer arrives as -1 -- which is what made those fields look unusable in the first place. Both ends of every ordinal range still decode, including the full `Cardinal` and `UInt64` ranges.
- Two cases beyond the ticket, found while measuring it. The 64-bit types wrapped into **each other**: `High(UInt64)` cast to `Int64` stored -1, and `Int64` -1 cast to `UInt64` stored 18446744073709551615 -- a sign reinterpretation reported as a successful conversion. And an `Int64` **subrange** is declarable and had the identical defect: 20000000000 cast into a declared `0..10000000000` stored 20000000000. Both are refused now.
- Bounds are decided in exactly one routine, reached from every write, so a limit cannot be right in one conversion path and wrong in another. Deliberately NOT widened past the integer family: measured on all four versions, the RTL already refuses `tkInteger` to an enum, to a char, and a float to an integer outright, so there is no silent path there -- and range-checking enums would break the extended Booleans, which store `True` as all-bits-set.
- Behaviour confirmed rather than assumed: a rejected write leaves the destination exactly as it was -- the same value, or still null, or a tri-state still in the `Value` state with its old contents -- because every refusal happens before any field is touched.
[#26](https://github.com/radprogrammer/radNullableTypes/issues/26)

## v0.7.72.0
- Fix: an exact 4-decimal `Currency` and a `UInt64` above `High(Int64)` no longer corrupt on decode under Delphi 10.4 Sydney. `NumericText` took the numeric token with `TJSONNumber.Value`, and on that version the accessor does not return the token -- it *renders* the parsed number. A node parsed from `123456789012345.6789` read back as `123456789012346`, and `High(UInt64)` came back as text `TryStrToUInt64` rejects, the accessor having already tried to render it as a signed integer. It now reads through `ToJSON`, which returns the token verbatim on every supported version. The quoted-numeric tolerance still reads `Value`, because a `TJSONString`'s `ToJSON` would put the quotes back.
- Purely a decode defect: measured on all four versions, `ValueToJSON` emitted the exact `123456789012345.6789` and `18446744073709551615` tokens the whole time. One of the two failing tests was itself part of it -- `JsonRoundTripUInt64AboveDoublePrecision` asserted the **serialised** form through `.Value`, which cannot represent a `UInt64` above `High(Int64)` on 10.4, so it reported a decode failure for an assertion-side one.
- The `Currency` serialised text is now pinned by its own assertion rather than only through a round trip, and a new test decodes a literal JSON payload this unit did not produce -- so the wire format is a guarantee rather than agreement between an encoder and a decoder that could both be wrong. The `Double` round-trip check added in v0.7.69.0 was excluded on 10.4 for exactly this defect and now runs on every version.
[#25](https://github.com/radprogrammer/radNullableTypes/issues/25)

## v0.7.71.0
- Fix: the tri-state RTTI writers leaked the previous managed value on Delphi 10.4 and 11. `SetTriStateUnset`, `SetTriStateNull` and `SetTriStateValue` replaced the whole nested `TNullable<T>` via `TRttiField.SetValue`, and on those versions `TValue.ExtractRawData` byte-copies a `tkMRecord` destination instead of treating it as managed -- so whatever the field held was never released. All three writers now clear or write the nested nullable **in place**, routing through the two-state `SetInstanceNull` / `SetInstanceValue`, which were always correct because they write the inner field rather than replacing a record.
- The defect was worse than the ticket recorded. It reported one aggregate count ("1 of 4"); measured per transition, **all four** affected paths released nothing on 10.4 and 11 -- value to Null, value to Unset, value to value, and the `TriStateFromJSON` convenience path -- and every reference accumulated: five successive replacements released none of the five. The record's own `Clear` was always correct, which is what made the writers' asymmetry visible.
- Worth knowing for anyone testing this area: the resulting STATE was correct throughout. The field read back as Null or Unset exactly as it should while the object it used to hold stayed alive, so no state assertion could see it -- only a release count. The new tests therefore count destructions, and the string case checks a `StringRefCount` rather than the stored value, because byte-copying a null nullable over the field zeroes the pointer and the value reads back empty either way.
- These tests are invisible on 12 and 13. With the fix reverted, 10.4 fails all three while 12 passes everything, since its RTL does not have the defect -- so a suite run only on the latest toolchain would prove nothing here.
[#24](https://github.com/radprogrammer/radNullableTypes/issues/24)

## v0.7.70.0
- Fix: the Variant conversions now honour the I-14 error contract. `TValue.FromVariant` raises for a Variant it cannot box at all -- a variant array being the plain case -- and it raises *before* `TryAsType` is reached, so `TryFromVariant` leaked `EVariantTypeCastError` from the very call meant to make it safe. A `Try` function that raises is the worst shape of the defect, because the caller has explicitly asked not to be raised at. It now returns False with a null output, and `FromVariant` raises `ENullableConversion` naming the target.
- Fix: `ToVariant<T>` leaked `EInvalidCast` for a `T` no Variant type represents, and now raises `ENullableConversion` naming the type. A null nullable still maps to `Variants.Null` for such a `T` rather than raising.
- Decided and documented: the GUID-to-Variant **capability is deliberately not added**. Measured across the declared aliases, `TGUID` is the only one that cannot make the trip -- the other thirteen round-trip correctly, including the extended Booleans, which go via a Boolean Variant and compare equal thanks to the normalisation added in v0.7.63.0. The RTL has no GUID/Variant conversion in either direction, so supporting it would mean encoding to a string here *and* parsing one back in `FromVariant`: a new feature on both sides rather than an error-contract fix. `TNullableGuid` continues to work through JSON and `TValue`.
- Neither handler is a catch-all. `ToVariant` catches `EInvalidCast` and the `EVariantError` family (which is what `EVariantTypeCastError` descends from, confirmed rather than assumed); `TryFromVariant` catches `EVariantError` alone, which is precisely "this Variant cannot be converted". Anything else keeps propagating, so an unrelated defect is not reported as an unconvertible Variant. Note an unconvertible *scalar* already behaved correctly from the earlier #7 and #19 work -- only the cannot-box-at-all path needed fixing.
[#28](https://github.com/radprogrammer/radNullableTypes/issues/28)

## v0.7.69.0
- Fix: non-finite floats can no longer be encoded. `NaN` and the infinities previously emitted the bare tokens `NAN` and `INF`, which are not JSON at all -- RFC 8259 defines no literal for them, so no conforming parser reads them back and the value was unrecoverable rather than merely imprecise. `ValueToJSON` now raises `ENullableConversion` naming the type, checked once for the whole `tkFloat` branch so the date/time formats are covered too. `Currency` and `Comp` are fixed-point, cannot be non-finite, and are skipped.
- Fix: an out-of-range float is now rejected on decode instead of leaking or lying. `1e39` into a `Single` leaked `EOverflow` on 10.4 and 11 and silently became `+Inf` on 12 and 13 -- a value the wire never contained. `JSONToValue` range-checks before constructing and returns the value AS the target type, so the caller's unbox cannot narrow a second time. Non-finite input is refused for the same reason the encoder refuses to emit it. The runtime path is covered as well as `FromJSON<T>`.
- Fix: a `Double` now survives the JSON round trip exactly. `TJSONNumber.Create(Double)` rendered fewer significant digits than the type carries, so the Double immediately above 1 came out as `1` and the value was gone. The encoder now emits the SHORTEST text that parses back to the same value, which keeps ordinary numbers readable -- `0.1` stays `0.1` rather than becoming `0.10000000000000001` -- while `1.0000000000000002` gets the 17 digits it needs.
- Decided and documented: `Extended` is encoded at **Double** precision, not exactly. `FloatToStrF` cannot render more -- measured on 13 Florence Win32, where an 80-bit value of `1 + 1e-18` comes back as the text `1` at every width from 15 to 21 -- so a wider path would promise an exactness the RTL cannot deliver and would silently emit `1` for a value that is not 1. Double precision is also what JSON interoperability assumes in practice (RFC 8259 names IEEE 754 binary64).
- Note: on 10.4 Sydney the encoder now emits exact text but the decoder still normalises it back, so the end-to-end `Double` round trip there remains broken by [#25](https://github.com/radprogrammer/radNullableTypes/issues/25) rather than by this change. Confirmed by reading the same node through `.ToJSON`, which returns the full text. `Currency` round-trips are unchanged on every version.
[#30](https://github.com/radprogrammer/radNullableTypes/issues/30)

## v0.7.68.0
- Fix: NaN now has defined equality, hashing and ordering for `Single`, `Double`, `Extended` and aliases of them. A NaN equals a NaN, all NaNs hash alike, and NaN is the lowest value -- below every number, above only null. This follows .NET, where `Double.Equals` reports two NaNs equal while `==` does not, and for the same reason: a nullable that cannot find its own NaN key is not usable in the collections I-5 exists to serve. `Currency` and `Comp` are fixed-point, have no NaN, and keep delegating straight to the RTL.
- The RTL comparers the nullable delegated to were not NaN-safe, and not consistently unsafe either. Measured across all four versions: hashing a NaN **raised `EInvalidOp`** on 10.4 and 11, sorting a list containing one **raised `EAccessViolation`** there, and on 12 and 13 `Compare` reported NaN equal to *every* number -- which silently corrupts a sort rather than failing it. `Equals` also disagreed with `Compare` on every version. The original ticket knew only about the missed dictionary lookup; the two crashes and the compare-equal-to-everything behaviour were found while measuring it.
- This addendum deliberately outranks the one added in v0.7.63.0. That one says a wrapped value compares the way the language compares it, and IEEE says `NaN = NaN` is False -- so the two conflict. I-5's primary rule is a total, reflexive order fit for keys and sorting; matching the language operator is a means to that end, not an end in itself, and the precedence is now recorded in the invariant note.
[#33](https://github.com/radprogrammer/radNullableTypes/issues/33)

## v0.7.67.0
- Fix: the test runner no longer exits 0 when the runner itself fails before any test runs. `TDUnitXXMLNUnitFileLogger` raises if its output path cannot be created, and the `try/except` printed the message and fell through -- `System.ExitCode` is only ever set inside the `try` -- so the process exited 0 having run zero tests, which is byte-identical to a clean pass for anything reading the process status. A runner-level failure now exits 101: beside DUnitX's own 100 for a bad command line, and distinct from 1 for "tests failed". The handler claims the code only when nothing else has, because `TDUnitX.CheckCommandLine` sets 100 and *then* raises -- an unconditional assignment relabelled every bad command line as a runner error, which was measured rather than predicted.
- This is explicitly not what protects the pipeline, and the code comment says so: an exit code cannot catch a runner that reports counts it never gathered, so the delphici TEST action takes its verdict from the parsed results instead (#36). This fix is for direct invocation -- by hand, or from a script reading the process status.
- The same defect came from the shared ConsoleProject template and is fixed there too, so projects generated from it are born correct.
[#43](https://github.com/radprogrammer/radNullableTypes/issues/43)

## v0.7.65.0
- Docs: six corrections from the 0290225 review. The documented headless-build command was the substantial one -- `/p:DCC_Define="$(DCC_Define);CI"` is not merely shell-fragile, it is wrong in cmd.exe too. A command-line `/p:` sets a *global* MSBuild property that overrides the project's `<DCC_Define>DEBUG;$(DCC_Define)</DCC_Define>` outright, so the self-reference never expands and reaches the compiler as `-D$;CI`: a junk `$` symbol, with `DEBUG` silently lost. README and CONTRIBUTING now give a form verified in both cmd.exe and PowerShell, and explain why the value must stay quoted when MSBuild sees it and why the configuration's own define has to be restated.
- CONTRIBUTING no longer claims GitHub cannot disable pull requests -- it can, and the REST API exposes `has_pull_requests`. The no-PR policy is unchanged; it simply no longer leans on a false technical justification.
- The "Used in" issue form no longer requires consent to public README listing in order to submit, which contradicted both its own description and CONTRIBUTING. Both checkboxes are now optional, and the form warns that GitHub issues are public regardless of whether an entry is listed.
- README now links the DUnitX fork and the demo from its Tests section, and points at the test badge instead of quoting a test count that goes stale on every addition.
- README and invariant I-5 now name *which* .NET behaviour the ordering mirrors. .NET has two that disagree: this follows `Nullable.Compare` (null sorts below every value), not C#'s lifted relational operators (which return false when either operand is null), so `B < A` with a null `B` is True here and false in C#.
[#39](https://github.com/radprogrammer/radNullableTypes/issues/39)

## v0.7.64.0
- Declare the extended Boolean aliases: `TNullableByteBool`, `TNullableWordBool`, `TNullableLongBool` and the matching `TTriState*` three. These types were already supported surface -- `IsBooleanType` has always named all four Boolean types, v0.7.62.0 fixed their JSON round trip and v0.7.63.0 fixed their equality, ordering and hashing -- so naming them follows the alias block's own rationale, that a named type is easier to register with a serializer than an open generic. The tri-state set is mirrored because "mirroring the nullable set" is a claim that block makes and has to keep true. Each new alias walks the full contract, and `AliasesDenoteTheExercisedInstantiations` pins it to its instantiation.
- This also restores the coverage figure to 98.0%, with `radNullable.pas` back to 99.5% and a single accepted uncovered line (`TypeName`'s no-RTTI fallback). The twelve lines that v0.7.63.0 reported as unhit were never untested: Delphi attributes each closed generic to the unit that forced its generation, and before these aliases existed the only `TNullable<LongBool>` instantiations lived in the test units, which the coverage config filters out. Declaring the alias is what moves the attribution into the shipped unit -- the same mechanism that took the other eleven to 99.5% originally.
- The named comparer accessors deliberately do NOT grow to match: there is no `NullableByteBoolComparer`. An alias is about nameability for a serializer; an accessor is call-site ergonomics that #15 scoped to demonstrated need. The capability remains available generically through `TNullableComparer<LongBool>.DefaultEquality`.
[#42](https://github.com/radprogrammer/radNullableTypes/issues/42)

## v0.7.63.0
- Fix: `TNullable<ByteBool>`, `TNullable<WordBool>` and `TNullable<LongBool>` no longer disagree with the bare value about equality. Those three types treat ANY non-zero value as true and Delphi's own `=` operator honours that, but the RTL comparers compare them bitwise -- so a canonical True (all-bits-set, which is what the compiler builds) measured as unequal to a foreign true of `1`, with a different hash, a non-zero `CompareTo` and a missed dictionary lookup, while the bare `LongBool` reported the two equal. `Equals`, `CompareTo` and `GetHashCode` now normalise those three types together; fixing equality alone would have left the hash inconsistent with it. Plain `Boolean` is deliberately untouched, since its declared range is 0..1 and a value outside it is undefined rather than another representation of true. Recorded as an addendum to invariant I-5. A foreign representation reaches a field from a Windows `BOOL`, an FFI boundary or mapped memory -- the library's own JSON decoder has produced the canonical form since v0.7.62.0.
[#41](https://github.com/radprogrammer/radNullableTypes/issues/41)
- Note: the coverage figure drops from 98.0% to 95.8% without any code going untested. Twelve lines of the above are reported as unhit purely because of how Delphi attributes closed generics -- see [#42](https://github.com/radprogrammer/radNullableTypes/issues/42), which tracks the decision that would close the gap.

## v0.7.62.0
- Fix: `TNullable<ByteBool>`, `TNullable<WordBool>` and `TNullable<LongBool>` now survive a JSON round-trip with equality intact. `IsBooleanType` accepts all four Boolean types, but the extended three represent True as all-bits-set rather than 1, and the decoder stored `Ord(True)` -- producing a value that tested as true while comparing unequal to the original, which breaks the core equality guarantee (I-5). The decoder now asks the compiler for the requested type's own representation instead of assuming, so this cannot drift if the convention ever changes. The wire form was always correct, which is why a test asserting only the emitted JSON passed throughout; the new tests assert equality AND the decoded representation. Plain `Boolean` is unchanged.
[#31](https://github.com/radprogrammer/radNullableTypes/issues/31)

## v0.7.61.0
- Docs: both README JSON examples demonstrated an ownership bug and are corrected. The compile-time example read `J` after `J.Free` (and never declared `Age`); the runtime tri-state example invited the reader to uncomment `AddPair` while keeping a `finally` that freed the same child, which hands the parent a dangling reference and frees it twice. Both were reproduced at runtime before the fix -- the first surfaced as a bogus `ENullableConversion` off freed memory, the second as an access violation -- and the corrected runtime example now matches `projects/NullableDemo`, which had the right pattern all along. The collections example also created a dictionary and a list it never freed. Every Pascal snippet in the README is now compiled, and the runnable ones execute under leak reporting.
[#34](https://github.com/radprogrammer/radNullableTypes/issues/34)

## v0.7.60.0
- Fix: `TNullable<T>` with a 1-byte `T` (`Boolean`, `Byte`, `ShortInt`, `ByteBool`, `AnsiChar`) corrupted the caller's stack frame on Delphi 10.4 Sydney Win32. That compiler sizes the spill slot for a `const` record parameter from the record size, then stores the 32-bit reference into it -- so a 2-byte record got a 2-byte slot and the 4-byte store overwrote the saved `EBP`. The routine still returned the right answer, so the damage only surfaced later as an access violation inside an unrelated RTL finalizer. `TNullable<T>` is now padded to at least 4 bytes on that compiler and target only (new invariant I-16); a 1-byte `T` goes 2 -> 4 bytes there and a 2-byte `T` goes 4 -> 6, with no layout change on any other version, platform or `T`. Narrowing the parameters was measured and does not work -- the operators carry the same faulty prologue as the methods they delegate to -- so the record size is the fix. Every 1-byte `T` now walks the full contract, and the size guarantee is asserted directly, because a run that merely passes cannot distinguish "correct" from "silently corrupting".
[#23](https://github.com/radprogrammer/radNullableTypes/issues/23)

## v0.7.59.0
- Fix: a JSON object or array decoding into a string or character field is now rejected instead of silently overwriting the destination with an empty string. The string and char branches of `JSONToValue` read `AJSON.Value` directly so that a JSON number still decodes as its token text (deliberate, see #19), but `TJSONValue.Value` returns an empty string for a container -- so a structurally wrong payload was accepted and marked present rather than refused. On a `TTriState<T>` PATCH surface that erased stored data with nothing for a caller handling `ENullableConversion` to catch. A new `ScalarText` guard rejects the two container kinds and nothing else, so every scalar coercion the decoder already tolerated is unchanged.
[#29](https://github.com/radprogrammer/radNullableTypes/issues/29)

## v0.7.55.0
- Add test badge to readme

## v0.7.54.0
- Skip the demo's `readln` when no IDE/debugger is attached
[#22](https://github.com/radprogrammer/radNullableTypes/issues/22)

## v0.7.52.0
- Releases now carry `radNullableTypes-vW.X.Y.Z-source.zip`: the three units under `source/`, plus `LICENSE` and `README.md`. GitHub's auto-generated archives hold the whole repository -- the DUnitX test project, the demo, tooling, brand assets -- which is mostly noise for a consumer and invites opening a test project that will not build without DUnitX. The archive is built with `git archive` from the tag itself, so its contents match the tag by construction, and its entry list is asserted before the release is published rather than trusted.
[#21](https://github.com/radprogrammer/radNullableTypes/issues/21)

## v0.7.51.0
- Add `tools/tag-release.ps1`, the release-build gate, ahead of 1.0. It validates twelve preconditions before anything is created or pushed, then makes a signed annotated tag, pushes it, and creates the GitHub release with the matching CHANGELOG section as the body. Supports `-WhatIf`.
- The gate is what makes it a release *build*: the tag is refused unless the full `delphici-test.json` pipeline passes (clean, build, test, coverage), the committed coverage badge matches that fresh run, and the demo still compiles on every supported Delphi version -- 10.4 Sydney (the I-1 floor), 11 Alexandria and 12 Athens via the portable toolchains, with 13 Florence covered by the pipeline itself.
[#20](https://github.com/radprogrammer/radNullableTypes/issues/20)

## v0.7.49.0
- Issue templates added

## v0.6.48.0
- Fix: the conversion layer now honours its documented error contract everywhere. Six `JSONToValue` branches (`TDateTime`, `TDate`, `TTime`, `Boolean`, enum, `TGUID`) used hard `as TJSON...` casts and the raising RTL converters, so a wrong JSON kind leaked `EInvalidCast` and malformed-but-right-kind text leaked `EConvertError` -- both escaping the `ENullableConversion` contract that only the numeric branches had honoured since v0.1.12.0. The compile-time `FromValue<T>` / `FromJSON<T>` and the whole `ValueToJSON` encode path had the same gap. Decoder tolerance is deliberately unchanged: a quoted `"true"` or a numeric enum ordinal is still rejected, just cleanly.
[#19](https://github.com/radprogrammer/radNullableTypes/issues/19)
- Add `CONTRIBUTING.md`: pull requests are not accepted, issues are the recommended channel. Reuse and forking remain explicitly fine under MIT -- only upstream contribution is closed.
- Document invariants I-14 (every conversion failure raises `ENullableConversion`) and I-15 (an empty `TValue` means null in both layers), and correct three stale claims in the invariant note -- the core's interface-section dependencies, the deliberate re-narrowing of `{$RTTI EXPLICIT FIELDS}` after the two records, and the second `TTriStateTypeInfo` cache added with the tri-state bridge.

## v0.5.43.0
- Add `Test.radNullable.Aliases` -- every declared `TNullable*` and `TTriState*` alias now walks its full contract, so all 22 scalar instantiations are exercised rather than merely declared (`TGUID`, `Currency`, `Single`, `TDateTime` and friends had never executed a line). In Delphi each closed instantiation is separately generated code, so this is a real per-type guarantee.
- Close the last reachable gaps in `radNullable.pas` (99.5%): the nullable-vs-nullable `<>` operator, which was the one shape of the I-4 symmetric set never asserted, and the parameterless `ValueOrDefault` on a nullable that holds a value. The single remaining line is `TypeName`'s fallback for a `T` with no RTTI.
- The coverage badge now measures the three shipped units rather than everything the MAP resolves, so it reports the library (98.1%) instead of being dominated by test-helper generic instantiations that are not library code.
[#18](https://github.com/radprogrammer/radNullableTypes/issues/18)

## v0.5.42.0
- Fix: `TNullableRtti.SetInstanceValue` now treats an empty `TValue` as null instead of storing `Default(T)` with `HasValue` set. `TValue.Empty.TryCast` into the inner type succeeds with a default-constructed value, so an RTTI-driven serializer passing an absent member straight through would turn it into a present zero (or empty string). The runtime path now matches the compile-time `FromValue<T>`, which already documented this mapping; a managed `T` is released rather than pinned behind the null flag (I-7). `MakeNullable`'s own `IsEmpty` guard is now redundant but still correct.
[#17](https://github.com/radprogrammer/radNullableTypes/issues/17)

## v0.3.40.0
- Add error-path tests for the `TNullableRtti` conversion contract. Every reachable failure in `ValueToJSON` / `JSONToValue` and the runtime type guards now asserts both the `ENullableConversion` class and that the message names the target type (plus the JSON kind on a mismatch), so a message regression fails the suite rather than passing silently. Also covers two encode branches that had no test -- signed `Int64` and the plain-`Double` float fallthrough -- and the `otSByte` / `otUWord` arms of the ordinal bounds table. `radNullable.Rtti.pas` line coverage 89.5% to 97.2% (the remaining 8 lines are unreachable by construction or inlined at every call site). 95 tests.
[#16](https://github.com/radprogrammer/radNullableTypes/issues/16)
- `TriStateToJSON`'s defensive `else` branch now raises `ENullableConversion` instead of a bare `Exception`, so the unit never raises a foreign exception class. Kept as a guard rather than removed, so a future fourth presence state cannot be added unnoticed.

## v0.3.38.0
- DelphiCI automation added (Clean, Build, Test, Coverage)

## v0.2.37.0
- Housekeeping ahead of a possible release; no API or runtime behavior change.

## v0.1.24.0 - v0.1.36.0
- Lighter interface sections: `System.TypInfo` moved into the implementation of `radNullable.pas`, and `System.SysUtils` / `System.DateUtils` into that of `radNullable.Rtti.pas`. The core's interface now pulls only `System.SysUtils` and `System.Generics.Defaults`.
- The demo ships as `projects/NullableDemo/NullableDemo.dpr` alone; the committed `radNullable.Projects.groupproj` was removed (the IDE generates a `.dproj` locally).
- Test project: all six DUnitX fixtures are now listed in `radNullable.Tests.dproj`. Previously only the smoke fixture was, so the rest compiled solely via the `.dpr` uses clause.
- MIT license headers added to both source units, and the `LICENSE` copyright holder now matches them.
- Added brand assets under `assets/brand/` with a README logo and badges. Source files are UTF-8 without BOM and ASCII throughout.

## v0.1.23.0
- Add ready-made comparers for nullables: cached singleton accessors `TNullableComparer<T>.DefaultEquality` / `DefaultOrdering` (the .NET `EqualityComparer<T?>.Default` parity), plus a named equality-comparer set mirroring the scalar aliases (`NullableStringComparer` ... `NullableGuidComparer`). Pass one straight to a `TDictionary` / sorted collection instead of writing `TNullableComparer<T>.Create` at the call site. Delegates to the existing comparer (invariant I-8); no new semantics. Verified on the Delphi 10.4 floor.
[#15](https://github.com/radprogrammer/radNullableTypes/issues/15)

## v0.1.20.0
- Add a console demo (`projects/NullableDemo`) showing `TNullable<T>` basics and, as the headline, `TTriState<T>` emitting a JSON Merge Patch body (omit / null / value). Builds on the Delphi 10.4 floor through Delphi 13.
[#14](https://github.com/radprogrammer/radNullableTypes/issues/14)

## v0.1.17.0
- **Breaking (off-by-default option removed):** delete the `NULLABLE_IMPLICIT_UNWRAP` conditional-compilation option and the implicit `TNullable<T>` -> `T` operator it enabled. Unwrapping to a bare `T` is now always an explicit `T(N)` cast, keeping the type's compile-time null safety. Any code that had defined the symbol must switch to explicit casts.
[#12](https://github.com/radprogrammer/radNullableTypes/issues/12)

## v0.1.14.0
- Extend the `TNullableRtti` bridge to recognize `TTriState<T>` and drive its three-state serialization: `IsTriState` / `GetTriStateValueType` / `Presence`, per-instance `TryGetTriStateValue` and `SetTriStateUnset` / `SetTriStateNull` / `SetTriStateValue`, and the `TriStateToJSON` (omit / null / value) and `TriStateFromJSON` (absent / null / value) convenience pair. Recognition follows the same name+shape gate as `TNullable` (accepting `tkMRecord`); existing nullable paths are unchanged. Verified on the Delphi 10.4 floor.
[#2](https://github.com/radprogrammer/radNullableTypes/issues/2)

## v0.1.13.0
- Add `TTriState<T>` -- a three-state (Unset / Null / Value) presence type composed over `TNullable<T>`, for serialization surfaces that must distinguish "field omitted" from "field explicitly null" (JSON Merge Patch / cloud update-to-clear). Named after the states rather than `TOptional` (which connotes a two-state type). Includes flattened accessors (`IsUnset` / `IsNull` / `IsSet` / `HasValue` / `Value`), implicit lifts from a value and from `NullValue`, and `TTriState*` aliases. Verified to compile on the Delphi 10.4 floor. Governed by design-invariant I-13.
[#1](https://github.com/radprogrammer/radNullableTypes/issues/1)

## v0.1.12.0
- `TNullableRtti.JSONToValue` now tolerates numeric fields arriving as quoted JSON strings (the AWS "quoted large long" pattern) for `tkInteger` / `tkInt64` / `Currency` / `Double`, and raises `ENullableConversion` naming the target type and JSON kind on a genuine kind mismatch instead of leaking a raw `EInvalidCast`.
[#7](https://github.com/radprogrammer/radNullableTypes/issues/7)

## v0.1.11.0
- Fix: `TNullableRtti.JSONToValue` now range-checks `tkInteger` decode against the target type's declared ordinal bounds and raises `ENullableConversion` on overflow, instead of silently truncating (e.g. `40000` into a `SmallInt` field). Uses `OrdType` so `Cardinal`'s upper bound is handled correctly.
[#8](https://github.com/radprogrammer/radNullableTypes/issues/8)

## v0.1.10.0
- Fix: `TNullableRtti` Currency JSON conversion now preserves exact 4-decimal precision. Encode/decode previously routed `Currency` through `Double` (`AsCurrency` bound to the `Double` constructor; decode used `AsDouble`), losing precision for large amounts. Now uses `CurrToStr`/`StrToCurr` off the raw token text, with a precision-stressing round-trip test.
[#9](https://github.com/radprogrammer/radNullableTypes/issues/9)
- Document that `ValueToJSON` emits the raw Delphi identifier for non-Boolean enums as an intentional default; wire-name mapping is a consumer/serializer concern (tracked in [#10](https://github.com/radprogrammer/radNullableTypes/issues/10)).
- No change: `GetIsNull`'s `inline` directive is correct as-is (for a record method it belongs only on the declaration; the compiler rejects it on the implementation).
[#11](https://github.com/radprogrammer/radNullableTypes/issues/11)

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