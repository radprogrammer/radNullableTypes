# Dev Note -- Design Invariants

Internal architecture notes for **radNullableTypes**

Design invariants are rules that must hold across all components of the system.

They are different from implementation details:
- Implementation details may change as the code evolves.
- Invariants must remain true regardless of refactoring.

If a future design change requires violating an invariant,
the invariant must be revised here first before code changes proceed.

Each invariant states:
- the rule
- why it exists
- what breaks if it is violated

The two core units are deliberately layered so that merely declaring a nullable
field does not pull heavy RTLs into the declaring unit:

- `radNullable.pas` -- the core `TNullable<T>` and `TTriState<T>` records. Its
  INTERFACE section uses only `System.SysUtils` and `System.Generics.Defaults`;
  `System.TypInfo` is used from the implementation section alone (it is needed only
  by `TypeName`). Keeping it out of the interface means a unit that merely declares
  a nullable field does not transitively see `System.TypInfo` either.
- `radNullable.Rtti.pas` -- all `Variant` / `TValue` / JSON conversions, isolated
  behind `TNullableRtti` so the core stays free of `System.Rtti`, `System.Variants`,
  and `System.JSON`.

---

## I-1: Delphi 10.4 Sydney is a hard floor

Rule:
The library requires Delphi 10.4 Sydney (`CompilerVersion >= 34.0`) or later.
`radNullable.pas` issues a `{$MESSAGE FATAL}` below that version and must not be
made to compile on an earlier one by weakening the design.

Why it exists:
The custom managed-record `Initialize` operator (10.4+) is what guarantees a
freshly declared `TNullable<T>` local reads as null rather than stack garbage.
Without it, a record with no managed fields (e.g. `TNullable<Integer>`) declared
as a local would start with whatever was on the stack.

What breaks if violated:
On earlier compilers a declared-but-unassigned nullable reads as a nondeterministic
value/null, so `IsNull` / `HasValue` are unreliable and the entire null-safety
contract collapses silently.

---

## I-2: Private fields are exposed to RTTI on purpose

Rule:
`radNullable.pas` opens `{$RTTI EXPLICIT FIELDS([vcPrivate, vcProtected,
vcPublic])}` before `TNullable<T>` and `TTriState<T>`, exposing `FValue` /
`FHasValue` and `FNullable` / `FIsSet`. That exposure must not be removed or
narrowed while those two records are declared.

It is then deliberately closed again with `{$RTTI EXPLICIT FIELDS([vcPublic,
vcPublished])}` immediately after them, scoping the private-field exposure to
exactly the two records the bridge reaches into: `TNullableComparer<T>` and the
alias block that follow have no fields the bridge reads. That second directive is
part of this invariant rather than a breach of it -- do not "restore" the broad
form over the rest of the unit.

Why it exists:
The entire runtime layer of `radNullable.Rtti` (`Inspect`, `IsNullable`,
`TryGetInstanceValue`, `SetInstanceValue`, ...) reads and writes those private
fields through RTTI, and RTTI-driven serializers reach them to persist a nullable
at all. Without the directive a `TNullable<T>` serializes as an empty object.

What breaks if violated:
`Inspect` silently stops recognising nullables: every `IsNullable` call returns
False with no error, all runtime conversions fail to find the fields, and serializers
emit empty objects. The failure is invisible -- no exception, just wrong output.

---

## I-3: Conversion direction is asymmetric -- implicit in, explicit out

Rule:
`Implicit` operators convert a value (or the null sentinel) *into* `TNullable<T>`.
Converting *out* to the bare `T` is `Explicit` only -- there is no implicit
`TNullable<T>` -> `T` operator. Unwrapping is always a deliberate `T(N)` cast.

Why it exists:
An implicit unwrap lets a null escape into ordinary code with no visible null check --
in `T`-context that has no competing operator (assignment to a `T`, a `T`-typed
argument, arithmetic) it makes null-unsafe code compile and then raise at runtime,
defeating the type's compile-time null safety. Requiring an explicit cast out keeps
null from leaking silently and makes the unwrap a deliberate, greppable act.

What breaks if violated:
Nulls propagate into code that never checked for them, surfacing as an
`ENullableValueMissing` far from the assignment that introduced them, instead of a
compile error at the point the value was used as a bare `T`.

History: a `NULLABLE_IMPLICIT_UNWRAP` define once restored the implicit unwrap as a
migration aid (off by default). It was removed (#12): it defeated the null safety
above, and its stated justification -- comparison ambiguity -- no longer held once the
mixed comparison operators (I-4) were added, since those win overload resolution over
the unwrap path.

---

## I-4: Mixed comparison operators must be provided symmetrically

Rule:
Equality and inequality operators are declared for all three operand shapes --
`TNullable<T>` vs `TNullable<T>`, `TNullable<T>` vs `T`, and `T` vs `TNullable<T>`
-- plus the `TNullValue` sentinel pairings. The full set must stay symmetric; do not
drop a side.

Why it exists:
Without both sides present, the compiler is free to either lift the bare `T` into a
nullable or unwrap the nullable to a `T`, and which it picks has varied by compiler
version. The explicit mixed overloads make comparisons resolve deterministically.

What breaks if violated:
`N = SomeValue` compiles to different semantics on different Delphi versions, or
fails to compile, depending on which coercion the compiler selects.

---

## I-5: Null semantics are .NET-style, not SQL three-valued logic

Rule:
`null = null` is True (two nulls are equal). Ordering is a *total* order in which
null sorts below every value: `Null < AnyValue` is True (not Unknown). `CompareTo`
is the single source of truth from which all four ordering operators (`<`, `<=`,
`>`, `>=`) derive.

Why it exists:
The type mirrors .NET `Nullable<T>` and must be usable as a dictionary key and a
sort key, which requires a total, reflexive equality and a total order. SQL's
three-valued logic (where `null = null` and `null < x` are both Unknown) cannot
provide that.

WHICH .NET behaviour, precisely -- .NET has two and they disagree, so naming the one
being mirrored matters. The ordering follows `Nullable.Compare`, which treats null as
less than any value. It deliberately does NOT follow C#'s LIFTED RELATIONAL OPERATORS,
where `<`, `<=`, `>` and `>=` all return false when either operand is null. A C#
developer reading `B < A` with a null `B` would predict false; here it is true. The
lifted-operator behaviour is not an option for this type: a partial order cannot sort,
and `<` returning false in both directions would break every sorted collection. Equality
is the half where the two .NET behaviours agree (`null == null` is true in both), which
is why only the ordering needs this note.

What breaks if violated:
Nullables become unusable as keys/sort keys (a partial order breaks sorted
collections); code that assumes .NET semantics gets surprising results; and if the
ordering operators stop deriving from `CompareTo` they can disagree with each other.

Addendum -- a wrapped value compares the way the LANGUAGE compares it (#41):

`TNullable<T>` must not disagree with `T` about whether two values are equal. For all
but one family of types that follows automatically from delegating to
`TEqualityComparer<T>.Default` / `TComparer<T>.Default`. The exception is `ByteBool`,
`WordBool` and `LongBool`, whose documented contract is that ANY non-zero value is
true: Delphi's own `=` operator honours that, while the RTL comparers compare them
bitwise. So a canonical True (all-bits-set, which is what the compiler builds) measured
as unequal to a foreign true of 1 -- unequal, differently hashed, non-zero `CompareTo`,
and a missed dictionary lookup -- while the bare `LongBool` reported them equal.

`Equals`, `CompareTo` and `GetHashCode` therefore normalise those three types to
false/true before comparing, so any non-zero equals any non-zero, hashes alike, and
compares 0. The three members are normalised TOGETHER by rule: fixing equality alone
would leave the hash inconsistent with it, which is worse than the original divergence.

Plain `Boolean` is deliberately NOT normalised. Its declared range is 0..1, so a value
outside that range is undefined rather than "a true with another representation", and
Delphi's `=` on `Boolean` compares ordinals rather than truthiness. Normalising it would
be inventing semantics the language does not have.

Note this is a rule about the VALUE axis only; it does not touch null-vs-value, so
`null` still equals `null` and still sorts below every value for these types too. Where
a foreign representation comes from, now that the JSON decoder produces the canonical
form (#31): a Windows `BOOL`, an FFI boundary, or mapped memory.

Addendum -- NaN is defined, and this one OUTRANKS the language operator (#33):

For `Single`, `Double`, `Extended` and any alias of them (`TDateTime`, `TDate`, `TTime`),
NaN is given explicit semantics rather than inherited from the RTL:

    NaN equals NaN, and equals nothing else.
    All NaNs hash alike.
    null < NaN < every number -- NaN is the lowest VALUE, above only null.

This deliberately contradicts the addendum above. IEEE says `NaN = NaN` is False and the
language operator agrees, so "compares the way the language compares it" would leave the
type unusable in exactly the collections I-5 exists to serve. .NET resolves the same
conflict the same way -- `Double.Equals` reports two NaNs equal while `==` does not --
and for the same reason. WHERE THE TWO ADDENDA CONFLICT, THIS ONE WINS: I-5's primary
rule is a total, reflexive order fit for keys and sorting; matching the language operator
is a means to that end, not an end in itself.

Why it exists (measured across all four supported versions, not inferred):
The RTL comparers the nullable used to delegate to are not NaN-safe, and they are not
consistently unsafe either -- behaviour changed between 11 and 12.

    surface                          10.4 / 11            12 / 13
    TEqualityComparer.Equals         False                False
    TComparer.Compare(NaN, NaN)      -1                   0
    TComparer.Compare(NaN, 1.0)      -1                   0
    GetHashCode on a NaN             raises EInvalidOp    hashes alike
    dictionary add then lookup       raises EInvalidOp    silent miss
    TList.Sort with a NaN present    raises EAccessViolation   sorts

Four distinct breakages of the I-5 promise, two of them hard failures on the floor
version, and `Equals` disagreeing with `Compare` on every version. `Compare` reporting 0
for NaN against ANY number on 12/13 is the worst of them: it makes NaN compare equal to
everything, which silently corrupts a sort rather than failing it.

What breaks if violated:
A float nullable cannot be a dictionary key or a sort key -- the two uses I-5 is written
to guarantee. On 10.4 and 11 that surfaces as an exception thrown from inside
`ContainsKey` or `Sort`, which no caller expects from a lookup; on 12 and 13 it is worse,
because a missed key and a mis-ordered list are silent. `Currency` and `Comp` are
deliberately excluded: they are fixed-point and have no NaN, so they keep delegating
straight to the RTL.

---

## I-6: Initialize sets only FHasValue and never touches FValue

Rule:
The `Initialize` operator must set `FHasValue := False` and must not assign to
`FValue`.

Why it exists:
The compiler has already zero-initialized any managed part of `FValue` before
`Initialize` runs. Assigning over a string or interface field that has not yet been
initialized would operate on a garbage reference and corrupt a reference count.

What breaks if violated:
Reference-count corruption for any `T` with managed fields (`string`, interfaces,
dynamic arrays) -- manifesting as heap corruption or premature frees far from the
declaration site.

---

## I-7: Clearing a nullable also clears its stored value

Rule:
`Clear` (and the runtime `SetInstanceNull`) must reset `FValue` to `Default(T)` in
addition to setting `FHasValue := False`.

Why it exists:
If a managed `T` (string, interface, object reference held by value) were left in
`FValue` behind a null flag, the nullable would keep that resource alive invisibly.

What breaks if violated:
A null nullable silently pins a string/interface/object alive, causing memory leaks
or delayed releases that are hard to trace back to a "cleared" value.

---

## I-8: TNullableComparer<T> is required for use as a key or sort key

Rule:
When a `TNullable<T>` is used as a dictionary key or in a sorted collection, callers
must supply `TNullableComparer<T>` (which delegates to the record's own `Equals` /
`GetHashCode` / `CompareTo`). The stock record comparer must not be relied on.

Why it exists:
The default `TEqualityComparer` for records falls back to a byte-wise comparison,
which is wrong for any `T` with managed fields and does not honour the null-equality
and hashing rules in I-5.

What breaks if violated:
Two logically equal nullables hash or compare as unequal (or vice versa), producing
missed dictionary lookups and mis-sorted collections for any managed `T`.

Convenience (does not change the rule): ready-made cached accessors satisfy this
invariant without a per-call-site `Create` -- `TNullableComparer<T>.DefaultEquality`
and `DefaultOrdering` return shared singletons, and the named scalar set
(`NullableStringComparer` ... `NullableGuidComparer`) forwards to `DefaultEquality`.
They are thin accessors over `TNullableComparer<T>`; all equality/ordering logic still
lives in the record members (I-5) and the comparer, so no new comparison semantics are
introduced.

This is also why the Boolean-family normalisation in I-5 needed no change here: the
comparer delegates to `Equals` / `GetHashCode` / `CompareTo`, so it inherited the fix
rather than needing its own copy. A reader adding type-specific behaviour should put it
in the record members for the same reason.

---

## I-9: The JSON layer cannot express "absent" vs "null"

Rule:
`TNullableRtti.ToJSON` emits `TJSONNull` for a null nullable; a two-state nullable
has no third "absent" state. A serializer that must distinguish "omit the property"
from "emit null" (JSON Merge Patch, most cloud PATCH endpoints) must test `HasValue`
itself and skip the property before calling the JSON layer.

Why it exists:
`TNullable<T>` is a two-state type (value / null). The absent-vs-null distinction is
a three-state concept the type deliberately does not model, so it cannot be
synthesized inside the conversion layer.

The structured way to carry the third state is a distinct presence type, not a wider
nullable; see I-13.

What breaks if violated:
A caller that expects the JSON layer to omit null properties instead emits explicit
`null`s, overwriting fields on a PATCH endpoint that should have been left untouched.

---

## I-10: JSON ownership -- returned values are the caller's, passed values are not

Rule:
Every `TNullableRtti` function that returns a `TJSONValue` returns a newly allocated
instance owned by the caller. Functions that accept a `TJSONValue` do not take
ownership of it.

Why it exists:
A single, consistent ownership rule across the JSON layer is what lets callers reason
about lifetimes without inspecting each function.

What breaks if violated:
Double-frees (if the caller assumes the callee owns a passed value) or leaks (if the
caller assumes the callee freed a returned value).

---

## I-11: TNullableRtti keeps its RTTI context open for its lifetime

Rule:
`TNullableRtti` holds one `TRttiContext` open via `KeepContext` for the life of the
class and caches a description per `PTypeInfo` behind a single critical section --
`TNullableTypeInfo` in `FCache` and `TTriStateTypeInfo` in `FTriCache`, both guarded
by the same `FLock`. The cached `TRttiField` references are handed out to callers.

Why it exists:
`TRttiField` references are only valid while the owning `TRttiContext` pool is alive.
Caching them (for performance) is only sound because the context is deliberately kept
open; dropping the context would invalidate every cached field.

What breaks if violated:
Cached `TRttiField` handles dangle after the context pool is released, so runtime
field reads/writes corrupt memory or raise; without the lock the cache races under
concurrent first-inspection of the same type.

---

## I-12: Inspect recognises a nullable by name AND shape, not either alone

Rule:
`Inspect` classifies a type as a nullable only when it is a record whose name starts
with `TNullable<` AND which has an `FValue` field and an `FHasValue` field of type
`Boolean`. Both the name check and the shape check must remain. The record-kind gate
must accept `tkMRecord` as well as `tkRecord`: `TNullable<T>` declares the `Initialize`
operator required by I-1, which makes every instantiation a MANAGED record
(`tkMRecord`), never a plain `tkRecord`. Gating on `tkRecord` alone silently rejects
every real nullable -- the exact I-1-vs-recognition conflict that left the runtime
layer non-functional until the test suite caught it.

Why it exists:
Either check alone is too loose: an unrelated record could happen to have
`FValue`/`FHasValue` fields, and a future renaming scheme could change the type name.
Requiring both keeps false positives out of the RTTI-driven path. The `tkMRecord`
allowance exists because I-1 guarantees the type is always a managed record.

What breaks if violated:
A foreign record is mistaken for a nullable (name-only) and its fields are written
through, or a legitimately-shaped nullable is missed (shape-only) after a rename --
either way the runtime layer operates on the wrong memory.

---

## I-13: Absent-ness is modeled by a distinct presence type, never by overloading null

Rule:
The value axis (null vs. value) and the presence axis (absent vs. present in a
payload) are orthogonal and must live in separate types. `TNullable<T>` models only
the value axis and must never be widened to a third "absent"/"unset" state. A field
that must distinguish "omitted" from "explicitly null" -- JSON Merge Patch, AWS
update-to-clear semantics where `null` means "clear this attribute" and absent means
"leave unchanged" -- is modeled by a distinct presence-carrying type, `TTriState<T>`,
which **composes** `TNullable<T>` (a presence flag plus a nested `TNullable<T>`)
rather than replacing or reimplementing it. `TNullable<T>` remains the single source
of truth for null-vs-value.

The three states map to the wire cleanly, and the zero/`Initialize` state is the
natural default:

    default / Initialize  -> Unset  -> omit the property
    opt := NullValue      -> Null   -> emit  "field": null
    opt := someT          -> Value  -> emit  "field": <value>

No separate "unset" sentinel is needed: the presence flag being False *is* the zero
state. Because `TTriState<T>` is a managed record whose outer presence flag is a plain
Boolean, it needs its own `Initialize` (setting the flag False); the inner
`TNullable<T>` chains its own `Initialize` automatically. This keeps the 10.4+ floor
(I-1).

`TTriState<T>` is implemented in `radNullable.pas` and recognised/serialised by the
bridge in `radNullable.Rtti.pas` (see the RTTI-recognition note below). It exposes
flattened accessors -- `IsUnset` / `IsNull` / `IsSet` / `HasValue` / `Value` -- so a
caller never reaches through to `Nullable.Value`; the nested nullable is available as a
read-only `Nullable` property for the bridge and advanced use. Selecting *which*
serialized members get `TTriState<T>` remains a consumer-side (code-generator) concern
and is deliberately out of scope for this library: the library provides the type; the
generator decides, opt-in per demonstrated API need, never fleet-wide by default.

Why it exists:
Following from I-9, a two-state nullable cannot express absent-vs-null; that
distinction is a property of the wire/patch protocol, not of the value. Folding it
into `TNullable<T>` would force `null` to mean both "JSON null" and "field omitted",
which destroys the .NET-parity equality and total ordering of I-5 (two distinct
"empty" states have no well-defined `=` or sort position) and collapses the very
distinction I-9 depends on. Composing rather than flattening into a three-valued enum
keeps one code path for null-vs-value and lets the RTTI bridge reuse the `TNullable`
handling it already has.

What breaks if violated:
If absent-ness is pushed into `TNullable<T>` (or a flat three-valued enum replaces the
composition), the serializer emits explicit `null` where it meant to omit -- clobbering
a field on a PATCH/update endpoint that should have been left unchanged (the I-9
failure mode, now structural) -- and `null = null` equality plus the total order of I-5
become ill-defined across the two "empty" states.

RTTI recognition (companion to I-12):
The bridge recognizes a `TTriState<T>` the same belt-and-braces way it recognizes a
nullable -- a managed record (`tkMRecord`) whose name starts with `TTriState<`, carrying
an `FIsSet: Boolean` presence field AND an `FNullable` field that is itself a recognised
`TNullable<T>`. Requiring the nested field to be a real nullable (not just any record)
is what keeps a foreign look-alike out. The field names `FNullable` / `FIsSet` are
therefore load-bearing: renaming them, or dropping the nested type below a nullable,
silently makes `IsTriState` return False and the three-state serialization stops
engaging -- the same invisible-failure class as the tkMRecord gap in I-12.

---

## I-14: Every conversion failure raises ENullableConversion, naming what failed

Rule:
Every failure in the conversion layer of `radNullable.Rtti` raises
`ENullableConversion` (an `ENullable` descendant), and the message names the target
type -- plus, on a JSON-kind mismatch, the kind that actually arrived. No foreign
exception class may escape the unit: in particular no raw `EInvalidCast` from a hard
`as` cast, and no bare `Exception`.

Why it exists:
A caller of `FromJSON` / `JSONToValue` / `SetInstanceValue` needs exactly one
exception class to handle. A hard `(AJSON as TJSONNumber)` cast leaks
`EInvalidCast`, which is indistinguishable from an unrelated defect and says nothing
about which type failed to convert -- the gap #7 was filed for. Naming the target
type and the JSON kind is what makes a decode failure diagnosable in a serializer
walking dozens of fields.

What breaks if violated:
A consumer's `except on ENullableConversion` quietly stops catching decode failures,
so a malformed payload surfaces as an unhandled `EInvalidCast` far from the field
that produced it. `NumericText` is the guard that keeps the numeric branches inside
the contract by accepting a quoted numeric string and raising cleanly on anything
else. The whole contract is pinned by the error-path tests in
`Test.radNullable.Rtti` (#16), which assert message CONTENT and not merely the
exception class -- a class-only assertion would let a message regression through.

Note: the unreachable `else` in `TriStateToJSON` is typed `ENullableConversion` for
this reason even though `TTriStatePresence` has exactly the three states handled
above. A guard that should never fire is still bound by the contract if it ever does.

---

## I-15: An UNTYPED empty TValue means null in both conversion layers

Rule:
A `TValue` carrying no type at all -- `TValue.Empty`, for which `TypeInfo` is `nil` --
maps to null in BOTH layers. `FromValue<T>(TValue.Empty)` returns a null nullable, and
`SetInstanceValue(..., TValue.Empty)` routes through `SetInstanceNull` rather than
storing anything. The guard in `SetInstanceValue` must run BEFORE the cast attempt.

A TYPED `TValue` is a VALUE, however empty its contents: a nil dynamic array, a nil
object reference, a nil interface and an empty string are all stored, with `HasValue`
set. The discriminator is `AValue.TypeInfo = nil`, never `AValue.IsEmpty`.

Why it exists:
`TValue.Empty.TryCast` into the inner type SUCCEEDS, yielding a default-constructed
value. Without an explicit, early guard the runtime path therefore stores
`Default(T)` and sets `FHasValue := True` -- a nullable reporting `HasValue` for a
value that was never supplied, while the compile-time path given the same input
returns null. An RTTI-driven serializer that reads an absent member into a `TValue`
and passes it straight through would turn "absent" into a present zero or empty
string. The ordering is load-bearing: a guard placed after the cast never fires,
because the cast has already succeeded.

What breaks if violated:
The two layers disagree on identical input, and absent values silently become
present defaults -- the null-vs-value confusion this library exists to prevent,
reintroduced at the serializer boundary where it is hardest to see. `MakeNullable`'s
own early-out is redundant rather than load-bearing; it is kept so the boxing path
does not depend on the callee for its early-out, and both behaviours are asserted
(#17).

Decision -- the discriminator is the TYPE, not the contents (#32):

The guards were originally written with `AValue.IsEmpty`, and that is a wider test than
this invariant's rationale above describes: every word of it is about `TValue.Empty` and
the `TryCast` behaviour, and none of it is about a value that merely happens to be empty.
`TValue.IsEmpty` is True for a nil dynamic array, a nil object, a nil interface, a nil
method, a nil pointer and a nil class reference -- all of which are PRESENT values. So a
present-but-empty `TBytes` round-tripped through `ToValue` / `FromValue` came back null,
and on the tri-state path it became an explicit `null`, which on a PATCH surface means
"clear this attribute". That is this invariant's own guard producing the confusion the
invariant exists to prevent.

Of the two options the ticket put, the decision is to DISTINGUISH the two cases rather
than document the loss. A serializer author handing this layer a present empty collection
expects it to stay present; "absent" and "empty" are different facts and the `TValue`
boundary is capable of carrying both, since `TValue.Empty` is the only shape with no
`TypeInfo`. Documenting the loss would have been cheaper, but it would have meant a
library built to keep null and value apart conceding that it cannot, in the one layer a
serializer actually talks to.

Measured while deciding, and worth keeping because it contradicts the ticket:

- An empty **string** was never affected. `GetIsEmpty` answers by `TypeKind`, and the
  string kinds fall through to `False`, so `TValue.From<string>('')` was always a value.
  The ticket lists it among the affected cases; it is not one.
- `Integer` 0, `Double` 0, `Boolean` False, a zeroed `TGUID` and
  `TValue.Make(nil, TypeInfo(T), ...)` are likewise all `IsEmpty = False`.
- The affected set is exactly `GetIsEmpty`'s explicit arms: `tkDynArray` of length 0,
  and nil `tkClass` / `tkInterface` / `tkMethod` / `tkPointer` / `tkProcedure` /
  `tkClassRef`.

Consequence that is easy to miss: once a typed empty reaches the cast, `TValue.TryCast`
and `TryAsType` must be called with `EmptyAsAnyType = False`. That parameter defaults to
True and makes an `IsEmpty` source convert SUCCESSFULLY to a zeroed value of ANY target
type, so with the new guard an empty source would silently satisfy an unrelated target
instead of being refused. The checked conversion passes False for exactly this reason.

---

## I-16: TNullable<T> is never 2 bytes on Delphi 10.4 Win32

Rule:
`SizeOf(TNullable<T>)` must be at least 4 on Delphi 10.4 Sydney, Win32. The private
`FPad104` field in `radNullable.pas` exists solely to guarantee that, and is compiled
in only for `{$IF Defined(WIN32) and (CompilerVersion = 34.0)}`. It must not be removed
without re-testing issue #23 on that exact toolchain.

Why it exists:
10.4's Win32 compiler sizes the spill slot for a `const` record parameter from the
RECORD size, then stores the 32-bit reference into it. When the record is 2 bytes --
any 1-byte `T`, so `Boolean`, `Byte`, `ShortInt`, `ByteBool`, `AnsiChar` -- the 4-byte
store overruns the slot and overwrites the saved `EBP` two bytes above it. The measured
prologue of `TNullable<Boolean>.Equals` on that compiler is:

    add  esp,0FFFFFFF8h          ; 8 bytes of locals
    mov  dword ptr [ebp-8],ecx   ; zero the interface temp
    mov  dword ptr [ebp-2],edx   ; 4-byte reference into a 2-BYTE slot

Padding to >= 4 bytes makes the slot wide enough. It is the record-level fix because
the operators have the same faulty prologue as the methods they delegate to -- a
by-value parameter and a `[Ref] const` parameter were both measured and both still
failed, so narrowing the signatures does not help.

What breaks if violated:
Nothing visible, at first. The routine reads the same four bytes back, so it returns
the CORRECT answer while the caller's frame pointer is already corrupt; the low word of
`EBP` keeps the pointer's high word. The failure surfaces later as an
`EAccessViolation` inside whichever RTL finalizer runs next (`@UStrClr`, `@IntfClear`),
at an address of the form `0x001A00xx`, with nothing pointing back at the real site.
That silence is why the guarantee is asserted as a SIZE in
`Test.radNullable.Aliases.OneBytePayloadsHonourTheContract` rather than by expecting a
crash: a passing run proves nothing on its own.

Scope:
Layout changes on that compiler and target ONLY, and only widens -- a 1-byte `T` goes
2 -> 4 bytes, a 2-byte `T` goes 4 -> 6. Nothing reads these offsets as constants: the
RTTI bridge resolves `FValue` / `FHasValue` by name (I-2, I-12), `MakeNull` zero-fills
via `TValue.Make`, and no persisted format depends on the record's in-memory size. A
consumer that links 10.4 Win32 objects built before and after this change must rebuild,
which pre-1.0 is acceptable.
