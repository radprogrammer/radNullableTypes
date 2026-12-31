unit radNullable;

(*

  TNullable<T> for Delphi 10.4 and higher

  https://github.com/radprogrammer/radNullableTypes

  License: MIT
  Copyright (c) 2026 Darian Miller


  radNullable
  ----------------
  A focused, dependency-light nullable value type for Delphi.

  Design decisions (see the header comments on each member for detail):

    * Value raises when null. Use ValueOrDefault / TryGetValue for lenient access.
    * Implicit conversion INTO TNullable<T>, Explicit conversion OUT of it.
      This avoids operator-resolution ambiguity and stops nulls from escaping
      silently: unwrapping to a bare T is always a deliberate T(N) cast.
    * null = null is True (matches .NET Nullable<T>).
    * Ordering is total, with null sorting below every value. This is NOT SQL
      three-valued logic: Null < AnyValue is True, not Unknown.
    * Requires Delphi 10.4 Sydney or later for the Initialize operator, which is
      what guarantees a freshly declared local variable reads as null rather
      than as stack garbage.

  Serialization: {$RTTI EXPLICIT FIELDS} below exposes the private fields so that
  RTTI-driven serializers can reach them. Variant / TValue / JSON conversions
  live in the companion unit radNullable.Rtti so that this unit stays free
  of System.Rtti and System.JSON.

*)

{$IF CompilerVersion < 34.0}
  {$MESSAGE FATAL 'radNullable requires Delphi 10.4 Sydney or later (custom managed record operators).'}
{$IFEND}

interface

uses
  System.SysUtils,
  System.Generics.Defaults;

type
  ENullable = class(Exception);
  ENullableValueMissing = class(ENullable);

  /// <summary>
  ///   Stateless sentinel used to express "no value" in assignments and comparisons.
  ///   Example use of the `NullValue` global:
  ///     N := NullValue;
  ///     if N = NullValue then ...
  /// </summary>
  TNullValue = record
  end;

  // Expose the private fields to RTTI so that RTTI-driven serializers can read and write FValue / FHasValue. 
  // Without this a TNullable<T> serializes as an empty object.
{$RTTI EXPLICIT FIELDS([vcPrivate, vcProtected, vcPublic])}

  /// <summary>
  ///   INTERNAL -- not part of the supported surface. It sits in the interface section
  ///   under protest, for two compiler reasons measured rather than guessed:
  ///   a generic type declared in the interface may not reference an implementation-local
  ///   symbol (E2506), and resolving the Single / Double / Extended overloads of
  ///   System.Math.IsNan from inside a generic method raises a compiler internal error
  ///   (F2084 C2262, on 13 Florence, against the Extended arm). Keeping the float work
  ///   in a non-generic routine is what avoids both. See the NaN addendum on I-5.
  /// </summary>
  TFloatSupport = record
  public
    /// <summary>
    ///   True when the AFloatKind-wide float at APtr is a NaN. AFloatKind is
    ///   Ord(TFloatType) + 1, or &lt;= 0 for a type that cannot be NaN.
    /// </summary>
    class function IsNanAt(APtr: Pointer; AFloatKind: Integer): Boolean; static;
  end;

  TNullable<T> = record
  private
    FValue: T;
    FHasValue: Boolean;
{$IF Defined(WIN32) and (CompilerVersion = 34.0)}
    { WORKAROUND -- Delphi 10.4 Sydney, Win32 ONLY. Do not remove without re-testing
      issue #23 on that exact toolchain.

      10.4's Win32 compiler sizes the spill slot for a `const` record parameter from the
      RECORD size, then stores the 32-bit REFERENCE into it. When SizeOf(TNullable<T>) is
      2 -- i.e. any 1-byte T: Boolean, Byte, ShortInt, ByteBool, AnsiChar -- the 4-byte
      store overruns the 2-byte slot and clobbers the saved EBP two bytes above it.
      Measured prologue of TNullable<Boolean>.Equals on that compiler:

          add  esp,0FFFFFFF8h          ; 8 bytes of locals
          mov  dword ptr [ebp-8],ecx   ; zero the interface temp
          mov  dword ptr [ebp-2],edx   ; 4-byte reference into a 2-BYTE slot

      The routine still computes the right answer (it reads the same four bytes back),
      so the damage is invisible until the corrupted EBP is popped: the caller's frame
      pointer keeps the pointer's high word, which is why every observed crash address
      was 0x001A00xx. It surfaced as an EAccessViolation inside whichever RTL finalizer
      ran next (@UStrClr, @IntfClear), never at the real site.

      Padding to >= 4 bytes makes the slot wide enough for the store, which fixes it for
      every member at once -- the operators have the same faulty prologue as the methods
      they delegate to, so narrowing the parameters alone does not help (both a by-value
      and a [Ref] const variant were measured and still failed).

      Affects layout ONLY on this compiler and target, and only widens: a 1-byte T goes
      2 -> 4 bytes and a 2-byte T goes 4 -> 6. Nothing reads these offsets as constants
      (the RTTI bridge resolves FValue / FHasValue by name), so this is a size change,
      not a contract change. See I-16. }
  {$HINTS OFF}
    FPad104: array[0..1] of Byte;
  {$HINTS ON}
{$IFEND}
    function GetValue: T;
    procedure SetValue(const AValue: T);
    function GetIsNull: Boolean; inline;
    class function TypeName: string; static;

    { Boolean-family normalisation -- see the I-5 addendum. ByteBool / WordBool /
      LongBool treat ANY non-zero value as true, and Delphi's own `=` honours that,
      but the RTL comparers compare them bitwise. Cached per closed instantiation so
      the type test happens once, not on every comparison. 0 = not yet determined,
      1 = one of the three, 2 = anything else. A benign race just recomputes the same
      answer, so no lock is needed (the same reasoning as TNullableComparer's
      singleton). }
    class var FBoolFamily: Integer;
    class function IsBoolFamily: Boolean; static;
    class function BoolIsTrue(const AValue: T): Boolean; static;

    { NaN handling -- see the second I-5 addendum. Cached per closed instantiation like
      FBoolFamily: 0 = not yet determined, otherwise Ord(FloatType) + 1 for a NaN-capable
      float and -1 for everything else. Storing the float KIND rather than a plain flag
      lets ValueIsNan pick the right width without re-reading the RTTI each call. }
    class var FFloatKind: Integer;
    { Split so the INLINE part is just the cached test. The RTTI work lives in
      InitFloatKind, which runs once per closed instantiation and must NOT be inline: a
      body calling GetTypeData cannot be expanded while System.TypInfo is only in the
      implementation uses clause, and the compiler emits H2445 saying so -- which the
      release pipeline fails on (failOnHint). Outlining it is also simply the right shape:
      a twenty-line body doing RTTI lookups is a poor inline candidate, a two-instruction
      cache read is a good one. See #45. }
    class function IsNanCapable: Boolean; static; inline;
    class procedure InitFloatKind; static;
    class function ValueIsNan(const AValue: T): Boolean; static;
  public
    /// <summary>
    ///   Guarantees that a newly declared TNullable<T> reads as null. Without
    ///   this, a record with no managed fields (e.g. TNullable&lt;Integer&gt;)
    ///   declared as a local variable would start with whatever happened to be
    ///   on the stack.
    /// </summary>
    class operator Initialize(out ADest: TNullable<T>);

    constructor Create(const AValue: T);

    /// <summary>Returns a null instance. Equivalent to a cleared record.</summary>
    class function Null: TNullable<T>; static;

    /// <summary>Discards any value and returns the instance to the null state.</summary>
    procedure Clear;

    /// <summary>
    ///   Retrieves the value without raising. Returns False and sets AValue to
    ///   Default(T) when null.
    /// </summary>
    function TryGetValue(out AValue: T): Boolean;

    /// <summary>Returns the value, or Default(T) when null.</summary>
    function ValueOrDefault: T; overload;

    /// <summary>Returns the value, or ADefault when null.</summary>
    function ValueOrDefault(const ADefault: T): T; overload;

    /// <summary>
    ///   True when both are null, or when both hold values that compare equal.
    /// </summary>
    function Equals(const AOther: TNullable<T>): Boolean; overload;

    /// <summary>True when this holds a value equal to AValue. False when null.</summary>
    function Equals(const AValue: T): Boolean; overload;

    /// <summary>
    ///   Total ordering with null below every value. Returns &lt;0, 0 or &gt;0.
    ///   Two nulls compare equal.
    /// </summary>
    function CompareTo(const AOther: TNullable<T>): Integer;

    /// <summary>Hash consistent with Equals. Null hashes to 0.</summary>
    function GetHashCode: Integer;

    property HasValue: Boolean read FHasValue;
    property IsNull: Boolean read GetIsNull;

    /// <summary>
    ///   Raises ENullableValueMissing when null. Assigning marks the instance
    ///   as having a value, including when assigning Default(T).
    /// </summary>
    property Value: T read GetValue write SetValue;

    class operator Implicit(const AValue: T): TNullable<T>;
    class operator Implicit(const ANull: TNullValue): TNullable<T>;
    class operator Explicit(const AValue: TNullable<T>): T;

    { The mixed TNullable<T> / T overloads are what make comparisons resolve
      deterministically. Without them the compiler is free to either lift the
      bare T or unwrap the TNullable<T>, and which it picks has varied by
      compiler version. }
    class operator Equal(const ALeft, ARight: TNullable<T>): Boolean;
    class operator NotEqual(const ALeft, ARight: TNullable<T>): Boolean;
    class operator Equal(const ALeft: TNullable<T>; const ARight: T): Boolean;
    class operator NotEqual(const ALeft: TNullable<T>; const ARight: T): Boolean;
    class operator Equal(const ALeft: T; const ARight: TNullable<T>): Boolean;
    class operator NotEqual(const ALeft: T; const ARight: TNullable<T>): Boolean;

    class operator Equal(const ALeft: TNullable<T>; const ARight: TNullValue): Boolean;
    class operator NotEqual(const ALeft: TNullable<T>; const ARight: TNullValue): Boolean;
    class operator Equal(const ALeft: TNullValue; const ARight: TNullable<T>): Boolean;
    class operator NotEqual(const ALeft: TNullValue; const ARight: TNullable<T>): Boolean;

    { Derived from CompareTo, so null sorts below every value. }
    class operator LessThan(const ALeft, ARight: TNullable<T>): Boolean;
    class operator LessThanOrEqual(const ALeft, ARight: TNullable<T>): Boolean;
    class operator GreaterThan(const ALeft, ARight: TNullable<T>): Boolean;
    class operator GreaterThanOrEqual(const ALeft, ARight: TNullable<T>): Boolean;
  end;

  /// <summary>
  ///   Three-state presence value: Unset (absent) / Null / Value. Composes
  ///   TNullable&lt;T&gt; (the single source of truth for null-vs-value) with a
  ///   presence flag, so it can express the distinction a two-state nullable
  ///   cannot: "field omitted" vs "field explicitly null" -- JSON Merge Patch and
  ///   cloud update-to-clear semantics. See design-invariant I-13.
  ///
  ///   State -&gt; wire mapping (the zero/Initialize state is Unset):
  ///     default / Initialize  -&gt; Unset -&gt; omit the property
  ///     T := NullValue        -&gt; Null  -&gt; emit "field": null
  ///     T := someValue        -&gt; Value -&gt; emit "field": value
  ///
  ///   TTriState is deliberately NOT the default; most fields want two-state
  ///   TNullable&lt;T&gt; with omit-when-null. Use TTriState only where the API
  ///   distinguishes absent from null.
  /// </summary>
  TTriState<T> = record
  private
    { The nested nullable owns null-vs-value; FIsSet owns present-vs-absent. The
      RTTI bridge (radNullable.Rtti) reads both fields by name, so the field
      names and the RTTI EXPLICIT FIELDS exposure above are load-bearing. }
    FNullable: TNullable<T>;
    FIsSet: Boolean;
    function GetValue: T;
    procedure SetValue(const AValue: T);
    function GetIsUnset: Boolean;
    function GetIsNull: Boolean;
    function GetHasValue: Boolean;
  public
    /// <summary>
    ///   Guarantees a freshly declared TTriState&lt;T&gt; reads as Unset. The
    ///   nested TNullable chains its own Initialize; only the presence flag needs
    ///   clearing here.
    /// </summary>
    class operator Initialize(out ADest: TTriState<T>);

    /// <summary>Constructs the Value state.</summary>
    constructor Create(const AValue: T);

    /// <summary>Returns the Null state (present, explicitly null).</summary>
    class function Null: TTriState<T>; static;

    /// <summary>Returns the Unset state (absent). Equivalent to a fresh instance.</summary>
    class function Unset: TTriState<T>; static;

    /// <summary>Returns the instance to the Unset state, releasing any value.</summary>
    procedure Clear;

    /// <summary>The value, or Default(T) when Unset or Null.</summary>
    function ValueOrDefault: T; overload;

    /// <summary>The value, or ADefault when Unset or Null.</summary>
    function ValueOrDefault(const ADefault: T): T; overload;

    /// <summary>True when the field is absent (not part of the payload).</summary>
    property IsUnset: Boolean read GetIsUnset;

    /// <summary>True when present and explicitly null.</summary>
    property IsNull: Boolean read GetIsNull;

    /// <summary>True when present at all (Null or Value) -- i.e. participates in the payload.</summary>
    property IsSet: Boolean read FIsSet;

    /// <summary>True when present and holding a value.</summary>
    property HasValue: Boolean read GetHasValue;

    /// <summary>
    ///   The value. Raises ENullableValueMissing when Unset or Null. Assigning
    ///   moves the instance to the Value state.
    /// </summary>
    property Value: T read GetValue write SetValue;

    /// <summary>The composed two-state nullable (null-vs-value), for callers that want it.</summary>
    property Nullable: TNullable<T> read FNullable;

    class operator Implicit(const AValue: T): TTriState<T>;
    class operator Implicit(const ANull: TNullValue): TTriState<T>;
  end;

{$RTTI EXPLICIT FIELDS([vcPublic, vcPublished])}

type
  /// <summary>
  ///   Comparer for using TNullable&lt;T&gt; as a dictionary key or in sorted
  ///   collections. The stock TEqualityComparer for records falls back to a
  ///   byte-wise comparison, which is wrong for any T with managed fields.
  ///     Dict := TDictionary&lt;TNullable&lt;string&gt;, Integer&gt;.Create(
  ///       TNullableComparer&lt;string&gt;.Create);
  /// </summary>
  TNullableComparer<T> = class(TInterfacedObject, IEqualityComparer<TNullable<T>>, IComparer<TNullable<T>>)
  private
    { Cached, process-lifetime singleton. The comparer is stateless, so one shared
      instance serves every call and exposes both interface views by a direct (compile-
      time, GUID-free) cast -- IEqualityComparer<T> / IComparer<T> carry no IID, so a
      runtime QueryInterface is not available. FInstancePtr is the published raw pointer
      (atomic read/write); FKeepAlive holds the one reference that keeps the object alive
      and is released automatically at unit finalization, so nothing leaks at shutdown. }
    class var FInstancePtr: Pointer;
    class var FKeepAlive: IInterface;
    class function DefaultInstance: TNullableComparer<T>; static;
  public
    function Equals(const ALeft, ARight: TNullable<T>): Boolean; reintroduce;
    function GetHashCode(const AValue: TNullable<T>): Integer; reintroduce;
    function Compare(const ALeft, ARight: TNullable<T>): Integer;

    /// <summary>
    ///   Shared cached equality comparer for TNullable&lt;T&gt; -- the .NET
    ///   EqualityComparer&lt;T?&gt;.Default parity. Repeated calls for the same T
    ///   return the same instance. Use as a TDictionary / hash-set comparer.
    /// </summary>
    class function DefaultEquality: IEqualityComparer<TNullable<T>>; static;

    /// <summary>
    ///   Shared cached ordering comparer for TNullable&lt;T&gt; (null sorts below every
    ///   value; see CompareTo). Repeated calls for the same T return the same instance.
    ///   Use with sorted collections / TList&lt;TNullable&lt;T&gt;&gt;.Sort.
    /// </summary>
    class function DefaultOrdering: IComparer<TNullable<T>>; static;
  end;

  { Named aliases. Worth declaring even though they are only shorthand: a named
    type is far easier to register with a serializer than an open generic
    instantiation. }
  TNullableString   = TNullable<string>;
  TNullableBoolean  = TNullable<Boolean>;
  TNullableInteger  = TNullable<Integer>;
  TNullableInt64    = TNullable<Int64>;
  TNullableSingle   = TNullable<Single>;
  TNullableDouble   = TNullable<Double>;
  TNullableCurrency = TNullable<Currency>;
  TNullableDate     = TNullable<TDate>;
  TNullableTime     = TNullable<TTime>;
  TNullableDateTime = TNullable<TDateTime>;
  TNullableGuid     = TNullable<TGUID>;

  { The extended Boolean types. DECISION (#42): these are declared because they are
    already supported surface, not to flatter a coverage number. radNullable.Rtti's
    IsBooleanType has always named all four Boolean types; #31 fixed their JSON round
    trip and #41 fixed their equality, ordering and hashing, so they now behave
    correctly end to end -- and the alias block's own rationale, that a named type is
    easier to register with a serializer than an open generic, applies to them exactly
    as it does to the eleven above.

    It also fixes a reporting gap, which is how the question surfaced. Delphi attributes
    each closed generic to the unit that forced its generation, so before these aliases
    existed the only instantiations of TNullable<LongBool> were the ones in the test
    units -- which the coverage config filters out -- leaving the #41 normalisation path
    reading as 0 hits while being fully tested. Declaring the alias is what pulls the
    instantiation into this unit, exactly as it did for the other eleven (#18). }
  TNullableByteBool = TNullable<ByteBool>;
  TNullableWordBool = TNullable<WordBool>;
  TNullableLongBool = TNullable<LongBool>;

  { Tri-state aliases, mirroring the nullable set. A named type is far easier to
    register with a serializer than an open generic instantiation. }
  TTriStateString   = TTriState<string>;
  TTriStateBoolean  = TTriState<Boolean>;
  TTriStateInteger  = TTriState<Integer>;
  TTriStateInt64    = TTriState<Int64>;
  TTriStateSingle   = TTriState<Single>;
  TTriStateDouble   = TTriState<Double>;
  TTriStateCurrency = TTriState<Currency>;
  TTriStateDate     = TTriState<TDate>;
  TTriStateTime     = TTriState<TTime>;
  TTriStateDateTime = TTriState<TDateTime>;
  TTriStateGuid     = TTriState<TGUID>;

  { Mirrored for the extended Booleans too (#42). "Mirroring the nullable set" above is a
    claim the code has to keep true: growing the nullable block without these would have
    made that comment false, and TTriState<LongBool> is no less valid than
    TTriState<Boolean> on a PATCH surface. }
  TTriStateByteBool = TTriState<ByteBool>;
  TTriStateWordBool = TTriState<WordBool>;
  TTriStateLongBool = TTriState<LongBool>;

{ Named equality-comparer accessors, mirroring the scalar alias set. Each returns the
  shared, cached IEqualityComparer for its TNullable<...> -- pass one straight to a
  TDictionary / hash-set that keys on a nullable (invariant I-8) instead of writing
  TNullableComparer<...>.Create at the call site:
    Dict := TDictionary<TNullableString, Integer>.Create(NullableStringComparer);
  Ordering comparers (for sorted collections) are reached generically via
  TNullableComparer<T>.DefaultOrdering.

  DECISION (#42): this set deliberately does NOT grow with the extended Boolean aliases
  added above -- there is no NullableByteBoolComparer and friends. The two sets look
  parallel but exist for different reasons, so they need not stay one-to-one. An alias
  is about NAMEABILITY: a serializer needs a named type to register. An accessor is pure
  call-site ergonomics, and #15 scoped this set to demonstrated need and said explicitly
  not to add to it speculatively. No consumer keys a dictionary on a nullable LongBool,
  and the capability is already there generically via
  TNullableComparer<LongBool>.DefaultEquality, which is what the alias contract walk
  uses. Revisit if a consumer asks; adding three more public functions on the strength
  of symmetry alone is what #15 warned against. }
function NullableStringComparer: IEqualityComparer<TNullableString>;
function NullableBooleanComparer: IEqualityComparer<TNullableBoolean>;
function NullableIntegerComparer: IEqualityComparer<TNullableInteger>;
function NullableInt64Comparer: IEqualityComparer<TNullableInt64>;
function NullableSingleComparer: IEqualityComparer<TNullableSingle>;
function NullableDoubleComparer: IEqualityComparer<TNullableDouble>;
function NullableCurrencyComparer: IEqualityComparer<TNullableCurrency>;
function NullableDateComparer: IEqualityComparer<TNullableDate>;
function NullableTimeComparer: IEqualityComparer<TNullableTime>;
function NullableDateTimeComparer: IEqualityComparer<TNullableDateTime>;
function NullableGuidComparer: IEqualityComparer<TNullableGuid>;

var
  { Deliberately the only global. TNullValue is stateless, so unlike a typed
    NullString/NullInteger it cannot be corrupted by an accidental assignment.
    Named NullValue rather than Null to avoid colliding with System.Variants.Null. }
  NullValue: TNullValue;


implementation
uses
  System.TypInfo,
  { Only for IsNan, and only in the implementation section. System.Math is a leaf RTL unit
    with no Rtti / Variants / JSON pull-through, so the dependency-light contract that the
    radNullable / radNullable.Rtti split exists to protect is unaffected. }
  System.Math;


{ TFloatSupport }

class function TFloatSupport.IsNanAt(APtr: Pointer; AFloatKind: Integer): Boolean;
begin
  { AFloatKind is Ord(TFloatType) + 1, or <= 0 for a T that cannot be NaN. Compared as an
    integer rather than cast back to TFloatType: a non-float T would make that an
    out-of-range cast, and the test project builds with range checking on. }
  if AFloatKind = Ord(ftSingle) + 1 then
    Result := IsNan(PSingle(APtr)^)
  else if AFloatKind = Ord(ftDouble) + 1 then
    Result := IsNan(PDouble(APtr)^)
  else if AFloatKind = Ord(ftExtended) + 1 then
    Result := IsNan(PExtended(APtr)^)
  else
    Result := False;
end;


{ TNullable<T> }

class operator TNullable<T>.Initialize(out ADest: TNullable<T>);
begin
  { Do not touch FValue here. The compiler has already zero-initialized any
    managed part of it; assigning over a string or interface field that had not
    yet been initialized would corrupt a reference count. }
  ADest.FHasValue := False;
end;

constructor TNullable<T>.Create(const AValue: T);
begin
  FValue := AValue;
  FHasValue := True;
end;

class function TNullable<T>.Null: TNullable<T>;
begin
  Result.Clear;
end;

class function TNullable<T>.TypeName: string;
var
  LInfo: PTypeInfo;
begin
  LInfo := TypeInfo(T);
  if LInfo <> nil then
    Result := GetTypeName(LInfo)
  else
    Result := 'T';
end;

class function TNullable<T>.IsBoolFamily: Boolean;
var
  LInfo: PTypeInfo;
begin
  if FBoolFamily = 0 then
  begin
    LInfo := TypeInfo(T);
    { Plain Boolean is deliberately excluded: its declared range is 0..1, so a value
      outside it is undefined rather than another representation of true, and Delphi's
      `=` on Boolean compares ordinals rather than truthiness. See the I-5 addendum. }
    if (LInfo <> nil) and ((LInfo = TypeInfo(ByteBool)) or (LInfo = TypeInfo(WordBool)) or
      (LInfo = TypeInfo(LongBool))) then
      FBoolFamily := 1
    else
      FBoolFamily := 2;
  end;
  Result := FBoolFamily = 1;
end;

class function TNullable<T>.BoolIsTrue(const AValue: T): Boolean;
var
  LByte: PByte;
  I: Integer;
begin
  { Any non-zero byte means true -- exactly the rule the language operator applies, and
    width-agnostic, so there is no per-size branch to get wrong (and no unreachable arm
    for a size that cannot occur). Only ever called for the three types IsBoolFamily
    accepts, which are 1, 2 and 4 bytes wide.

    A raw byte scan rather than a TValue: the core unit must not pull in System.Rtti --
    keeping it out is the whole reason radNullable.Rtti is a separate unit. }
  LByte := @AValue;
  for I := 0 to SizeOf(T) - 1 do
    if LByte[I] <> 0 then
      Exit(True);
  Result := False;
end;

class procedure TNullable<T>.InitFloatKind;
var
  LInfo: PTypeInfo;
begin
  { Keyed on the float KIND, not on a list of type identities, so every alias of a real
    float is covered without enumerating them -- TDateTime, TDate and TTime are all
    ftDouble, and a consumer's own `type TPrice = type Double` would be too. Currency and
    Comp are tkFloat as well but are fixed-point and have no NaN, so they are excluded and
    keep delegating straight to the RTL comparers. }
  LInfo := TypeInfo(T);
  if (LInfo <> nil) and (LInfo^.Kind = tkFloat) and
    (GetTypeData(LInfo)^.FloatType in [ftSingle, ftDouble, ftExtended]) then
    FFloatKind := Ord(GetTypeData(LInfo)^.FloatType) + 1
  else
    FFloatKind := -1;
end;

class function TNullable<T>.IsNanCapable: Boolean;
begin
  if FFloatKind = 0 then
    InitFloatKind;
  Result := FFloatKind > 0;
end;

class function TNullable<T>.ValueIsNan(const AValue: T): Boolean;
begin
  { System.Math.IsNan examines the bit pattern rather than comparing, so it is safe on the
    versions where an ordinary float comparison raises EInvalidOp -- verified on 10.4
    Sydney and 12 Athens before this was relied on. Reading through a typed pointer at the
    cached width avoids any implicit conversion, which would defeat the point.

    SELF-CONTAINED by construction rather than by convention (#45). Every call site still
    short-circuits on IsNanCapable first, and that guard is kept for a measured reason --
    see below -- so this test is redundant on every path that exists today. It is here so
    the precondition cannot be violated by a call site added later, and so the routine is
    correct under complete Boolean evaluation -- the $B+ state -- whatever order the
    operands are evaluated in. Note this was never a latent BUG: IsNanAt is total, so a
    cold or unguarded call already answered False rather than misbehaving. What this
    removes is an implicit precondition, not a defect.

    DO NOT "simplify" by dropping the IsNanCapable guards at the four call sites now that
    this routine guards itself. That was built and benchmarked: without the guard every
    comparison of a NON-float T pays two ValueIsNan calls instead of short-circuiting on
    one IsNanCapable, and TNullable<Integer> Equals/CompareTo went 25-45 percent slower
    (20M iterations, Win64, three interleaved passes). The redundancy is load-bearing.

    ACCEPTED UNCOVERED LINE: the Exit(False) below never executes, and cannot, precisely
    because those guards mean IsNanCapable is already True whenever this is reached. Every
    float instantiation reports ValueIsNan at 4 of 5 blocks for that reason. Do not chase
    it -- reaching it would require removing the guards, which is the thing the paragraph
    above forbids. It joins the TypeName no-RTTI fallback in the accepted set (#18). }
  if not IsNanCapable then
    Exit(False);
  Result := TFloatSupport.IsNanAt(@AValue, FFloatKind);
end;

procedure TNullable<T>.Clear;
begin
  FValue := Default(T);
  FHasValue := False;
end;

function TNullable<T>.GetIsNull: Boolean;
begin
  Result := not FHasValue;
end;

function TNullable<T>.GetValue: T;
begin
  if not FHasValue then
    raise ENullableValueMissing.CreateFmt('TNullable<%s> has no value', [TypeName]);
  Result := FValue;
end;

procedure TNullable<T>.SetValue(const AValue: T);
begin
  FValue := AValue;
  FHasValue := True;
end;

function TNullable<T>.TryGetValue(out AValue: T): Boolean;
begin
  Result := FHasValue;
  if Result then
    AValue := FValue
  else
    AValue := Default(T);
end;

function TNullable<T>.ValueOrDefault: T;
begin
  if FHasValue then
    Result := FValue
  else
    Result := Default(T);
end;

function TNullable<T>.ValueOrDefault(const ADefault: T): T;
begin
  if FHasValue then
    Result := FValue
  else
    Result := ADefault;
end;

function TNullable<T>.Equals(const AOther: TNullable<T>): Boolean;
begin
  if FHasValue <> AOther.FHasValue then
    Exit(False);
  if not FHasValue then
    Exit(True); // both null
  if IsBoolFamily then
    Exit(BoolIsTrue(FValue) = BoolIsTrue(AOther.FValue)); // I-5 addendum
  if IsNanCapable and (ValueIsNan(FValue) or ValueIsNan(AOther.FValue)) then
    { NaN equals NaN and nothing else -- see the NaN addendum on I-5. Checked before
      delegating, because the RTL comparer answers False even for two NaNs. }
    Exit(ValueIsNan(FValue) and ValueIsNan(AOther.FValue));
  Result := TEqualityComparer<T>.Default.Equals(FValue, AOther.FValue);
end;

function TNullable<T>.Equals(const AValue: T): Boolean;
begin
  if not FHasValue then
    Exit(False);
  if IsBoolFamily then
    Exit(BoolIsTrue(FValue) = BoolIsTrue(AValue)); // I-5 addendum
  if IsNanCapable and (ValueIsNan(FValue) or ValueIsNan(AValue)) then
    Exit(ValueIsNan(FValue) and ValueIsNan(AValue)); // NaN addendum on I-5
  Result := TEqualityComparer<T>.Default.Equals(FValue, AValue);
end;

function TNullable<T>.CompareTo(const AOther: TNullable<T>): Integer;
begin
  if FHasValue then
  begin
    if AOther.FHasValue then
    begin
      if IsBoolFamily then
        { False < True, matching TComparer<Boolean>.Default, so the extended types order
          the same way the plain Boolean does. See the I-5 addendum. }
        Result := Ord(BoolIsTrue(FValue)) - Ord(BoolIsTrue(AOther.FValue))
      else if IsNanCapable and (ValueIsNan(FValue) or ValueIsNan(AOther.FValue)) then
      begin
        { NaN is the lowest VALUE -- above only null, below every number -- and two NaNs
          compare equal, so the order stays total and agrees with Equals. Intercepted
          before the RTL comparer, which on 10.4/11 reports -1 even for NaN against itself
          and on 12/13 reports 0 for NaN against ANY number. See the NaN addendum on I-5. }
        if ValueIsNan(FValue) and ValueIsNan(AOther.FValue) then
          Result := 0
        else if ValueIsNan(FValue) then
          Result := -1
        else
          Result := 1;
      end
      else
        Result := TComparer<T>.Default.Compare(FValue, AOther.FValue);
    end
    else
      Result := 1;  // value > null
  end
  else if AOther.FHasValue then
    Result := -1    // null < value
  else
    Result := 0;    // null = null
end;

function TNullable<T>.GetHashCode: Integer;
begin
  if not FHasValue then
    Exit(0);
  if IsBoolFamily then
    { Hash the NORMALISED truth value, so two values that Equals now calls equal also
      hash equal -- the half of the I-5 addendum that makes dictionary keying work.
      Routed through the Boolean comparer rather than returning 0/1 directly, so a
      TNullable<LongBool> holding true hashes the same as a TNullable<Boolean> holding
      true instead of inventing a second hash for the same logical value. }
    Exit(TEqualityComparer<Boolean>.Default.GetHashCode(BoolIsTrue(FValue)));
  if IsNanCapable and ValueIsNan(FValue) then
    { One hash for every NaN, so two values Equals now calls equal also hash equal. A
      fixed constant rather than the RTL hasher, which RAISES EInvalidOp on a NaN on 10.4
      and 11. The value is the canonical quiet-NaN bit pattern -- chosen only because it
      is stable, recognisable in a debugger, and not 0, which null already returns. }
    Exit(Integer($7FC00000));
  Result := TEqualityComparer<T>.Default.GetHashCode(FValue);
end;


{ Conversions }

class operator TNullable<T>.Implicit(const AValue: T): TNullable<T>;
begin
  Result.FValue := AValue;
  Result.FHasValue := True;
end;


class operator TNullable<T>.Implicit(const ANull: TNullValue): TNullable<T>;
begin
  Result.Clear;
end;

class operator TNullable<T>.Explicit(const AValue: TNullable<T>): T;
begin
  Result := AValue.GetValue; // raises when null
end;


{ Equality }

class operator TNullable<T>.Equal(const ALeft, ARight: TNullable<T>): Boolean;
begin
  Result := ALeft.Equals(ARight);
end;


class operator TNullable<T>.NotEqual(const ALeft, ARight: TNullable<T>): Boolean;
begin
  Result := not ALeft.Equals(ARight);
end;


class operator TNullable<T>.Equal(const ALeft: TNullable<T>; const ARight: T): Boolean;
begin
  Result := ALeft.Equals(ARight);
end;


class operator TNullable<T>.NotEqual(const ALeft: TNullable<T>; const ARight: T): Boolean;
begin
  Result := not ALeft.Equals(ARight);
end;


class operator TNullable<T>.Equal(const ALeft: T; const ARight: TNullable<T>): Boolean;
begin
  Result := ARight.Equals(ALeft);
end;


class operator TNullable<T>.NotEqual(const ALeft: T; const ARight: TNullable<T>): Boolean;
begin
  Result := not ARight.Equals(ALeft);
end;


class operator TNullable<T>.Equal(const ALeft: TNullable<T>; const ARight: TNullValue): Boolean;
begin
  Result := not ALeft.FHasValue;
end;


class operator TNullable<T>.NotEqual(const ALeft: TNullable<T>; const ARight: TNullValue): Boolean;
begin
  Result := ALeft.FHasValue;
end;


class operator TNullable<T>.Equal(const ALeft: TNullValue; const ARight: TNullable<T>): Boolean;
begin
  Result := not ARight.FHasValue;
end;


class operator TNullable<T>.NotEqual(const ALeft: TNullValue; const ARight: TNullable<T>): Boolean;
begin
  Result := ARight.FHasValue;
end;


{ Ordering -- total, null lowest. Not SQL three-valued logic. }

class operator TNullable<T>.LessThan(const ALeft, ARight: TNullable<T>): Boolean;
begin
  Result := ALeft.CompareTo(ARight) < 0;
end;


class operator TNullable<T>.LessThanOrEqual(const ALeft, ARight: TNullable<T>): Boolean;
begin
  Result := ALeft.CompareTo(ARight) <= 0;
end;


class operator TNullable<T>.GreaterThan(const ALeft, ARight: TNullable<T>): Boolean;
begin
  Result := ALeft.CompareTo(ARight) > 0;
end;


class operator TNullable<T>.GreaterThanOrEqual(const ALeft, ARight: TNullable<T>): Boolean;
begin
  Result := ALeft.CompareTo(ARight) >= 0;
end;


{ TNullableComparer<T> }

function TNullableComparer<T>.Equals(const ALeft, ARight: TNullable<T>): Boolean;
begin
  Result := ALeft.Equals(ARight);
end;


function TNullableComparer<T>.GetHashCode(const AValue: TNullable<T>): Integer;
begin
  Result := AValue.GetHashCode;
end;


function TNullableComparer<T>.Compare(const ALeft, ARight: TNullable<T>): Integer;
begin
  Result := ALeft.CompareTo(ARight);
end;


class function TNullableComparer<T>.DefaultInstance: TNullableComparer<T>;
var
  LNew: TNullableComparer<T>;
  LKeep: IInterface;
begin
  { Lazy, thread-safe singleton without a lock: build a candidate, then publish its
    pointer with an atomic compare-exchange. Exactly one thread wins the first publish
    and retains the keep-alive reference; a racing loser's candidate is freed when its
    local interface leaves scope. Reads of the published pointer are atomic, so a caller
    never sees a torn refcounted value. }
  if FInstancePtr = nil then
  begin
    LNew := TNullableComparer<T>.Create;
    LKeep := LNew; // AddRef -- keeps the candidate alive across the publish attempt
    if AtomicCmpExchange(FInstancePtr, Pointer(LNew), nil) = nil then
      FKeepAlive := LKeep; // won: retain for process life (released at unit finalization)
  end;
  Result := TNullableComparer<T>(FInstancePtr);
end;


class function TNullableComparer<T>.DefaultEquality: IEqualityComparer<TNullable<T>>;
begin
  Result := DefaultInstance; // implicit, GUID-free cast to the equality view
end;


class function TNullableComparer<T>.DefaultOrdering: IComparer<TNullable<T>>;
begin
  Result := DefaultInstance; // implicit, GUID-free cast to the ordering view
end;


{ Named scalar equality-comparer accessors }

function NullableStringComparer: IEqualityComparer<TNullableString>;
begin
  Result := TNullableComparer<string>.DefaultEquality;
end;


function NullableBooleanComparer: IEqualityComparer<TNullableBoolean>;
begin
  Result := TNullableComparer<Boolean>.DefaultEquality;
end;


function NullableIntegerComparer: IEqualityComparer<TNullableInteger>;
begin
  Result := TNullableComparer<Integer>.DefaultEquality;
end;


function NullableInt64Comparer: IEqualityComparer<TNullableInt64>;
begin
  Result := TNullableComparer<Int64>.DefaultEquality;
end;


function NullableSingleComparer: IEqualityComparer<TNullableSingle>;
begin
  Result := TNullableComparer<Single>.DefaultEquality;
end;


function NullableDoubleComparer: IEqualityComparer<TNullableDouble>;
begin
  Result := TNullableComparer<Double>.DefaultEquality;
end;


function NullableCurrencyComparer: IEqualityComparer<TNullableCurrency>;
begin
  Result := TNullableComparer<Currency>.DefaultEquality;
end;


function NullableDateComparer: IEqualityComparer<TNullableDate>;
begin
  Result := TNullableComparer<TDate>.DefaultEquality;
end;


function NullableTimeComparer: IEqualityComparer<TNullableTime>;
begin
  Result := TNullableComparer<TTime>.DefaultEquality;
end;


function NullableDateTimeComparer: IEqualityComparer<TNullableDateTime>;
begin
  Result := TNullableComparer<TDateTime>.DefaultEquality;
end;


function NullableGuidComparer: IEqualityComparer<TNullableGuid>;
begin
  Result := TNullableComparer<TGUID>.DefaultEquality;
end;


{ TTriState<T> }

class operator TTriState<T>.Initialize(out ADest: TTriState<T>);
begin
  { The nested FNullable is initialized by its own Initialize operator; only the
    plain presence flag would otherwise be stack garbage. }
  ADest.FIsSet := False;
end;

constructor TTriState<T>.Create(const AValue: T);
begin
  FNullable := AValue; // lifts to the Value state
  FIsSet := True;
end;

class function TTriState<T>.Null: TTriState<T>;
begin
  Result.FNullable := NullValue; // present, explicitly null
  Result.FIsSet := True;
end;

class function TTriState<T>.Unset: TTriState<T>;
begin
  Result.Clear;
end;

procedure TTriState<T>.Clear;
begin
  FNullable.Clear;
  FIsSet := False;
end;

function TTriState<T>.GetIsUnset: Boolean;
begin
  Result := not FIsSet;
end;

function TTriState<T>.GetIsNull: Boolean;
begin
  Result := FIsSet and FNullable.IsNull;
end;

function TTriState<T>.GetHasValue: Boolean;
begin
  Result := FIsSet and FNullable.HasValue;
end;

function TTriState<T>.GetValue: T;
begin
  { When Unset or Null the nested nullable is null, so this raises
    ENullableValueMissing -- Value is only valid in the Value state. }
  Result := FNullable.Value;
end;

procedure TTriState<T>.SetValue(const AValue: T);
begin
  FNullable := AValue;
  FIsSet := True;
end;

function TTriState<T>.ValueOrDefault: T;
begin
  if HasValue then
    Result := FNullable.Value
  else
    Result := Default(T);
end;

function TTriState<T>.ValueOrDefault(const ADefault: T): T;
begin
  if HasValue then
    Result := FNullable.Value
  else
    Result := ADefault;
end;

class operator TTriState<T>.Implicit(const AValue: T): TTriState<T>;
begin
  Result.FNullable := AValue;
  Result.FIsSet := True;
end;

class operator TTriState<T>.Implicit(const ANull: TNullValue): TTriState<T>;
begin
  Result.FNullable := NullValue;
  Result.FIsSet := True;
end;

end.
