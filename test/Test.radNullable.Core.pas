unit Test.radNullable.Core;

(*
  Core coverage for TNullable<T> (radNullable.pas).

  Each test maps back to a design invariant in
  docs/dev-note--design-invariants.md, so the suite is the executable form of
  that document: a refactor that breaks an invariant fails a test here.
*)

interface

uses
  DUnitX.TestFramework;

type
  { A managed interface whose backing object flips a flag on destruction, so a
    test can observe that a reference was actually released. }
  ICounted = interface
    ['{B1E2C3D4-5F6A-4B8C-9D0E-112233445566}']
  end;

  TCounted = class(TInterfacedObject, ICounted)
  private
    FDestroyed: PBoolean;
  public
    constructor Create(ADestroyed: PBoolean);
    destructor Destroy; override;
  end;

  { #48. A dynamic array is the third shape of managed T, alongside string and interface.
    Declared here rather than using System.SysUtils.TBytes so the assertions name a type
    this fixture owns -- the same reason the Rtti fixture declares its own TRttiBytes. }
  TCoreBytes = array of Byte;

  { An array whose ELEMENTS are reference-counted, which is what makes a dynamic array's
    release observable at all. DynArrayRefCount is not public (confirmed absent from the
    10.4 floor's System unit), so releasing a `array of Byte` cannot be seen directly --
    but releasing an array of interfaces releases its elements, and TCounted flips a flag
    when its last reference goes. Without this the release half of the dynamic-array test
    is vacuous: ValueOrDefault returns Default(T) without ever reading FValue, so it
    answers nil for a cleared nullable whether or not the payload was actually let go. }
  TCoreRefs = array of ICounted;

  { #45. A float alias used by NOTHING else in the suite. Each closed generic gets its own
    FFloatKind class var, so this is the only way to observe the lazy cache from a genuinely
    COLD state -- any type another test touches is already warm by the time this one runs. }
  TColdFloat = type Double;

  [TestFixture]
  TNullableCoreTests = class
  public
    // I-1 / I-6 : Initialize -- a freshly declared local reads as null
    [Test] procedure FreshValueTypeLocalIsNull;
    [Test] procedure FreshManagedTypeLocalIsNull;

    // Construction / state
    [Test] procedure CreateSetsValue;
    [Test] procedure NullFactoryIsNull;
    [Test] procedure ClearReturnsToNull;

    // I-7 : Clear releases the stored managed reference
    [Test] procedure ClearReleasesManagedReference;

    { #48. The other three managed-T lifetime paths. TNullable<T> declares only Initialize
      -- no Assign, Copy or Finalize -- so copying and finalization are compiler-generated
      field-wise operations over the single managed field, and these assert that really is
      refcount-correct instead of assuming it.

      How much each one guards was MEASURED rather than asserted, by breaking the library
      on purpose, and they differ:

      - ClearReleasesManagedString, CopyReleasesIndependently and
        DynamicArrayPayloadSurvivesCopyAndClear all FAIL if Clear stops releasing the
        payload (`FValue := Default(T)` removed). They are real nets over code in this
        unit.
      - ScopeExitReleasesManagedReference does NOT, and cannot be broken by adding a
        custom Finalize either: declaring `class operator Finalize` was measured to run
        ALONGSIDE the compiler's field finalization, not instead of it, so the payload is
        still released. It therefore pins a compiler guarantee rather than guarding this
        unit's own code -- worth keeping because the #13 interface-flag rework would
        change FHasValue from a Boolean to a managed IInterface and make the record's
        finalization shape load-bearing, but it should not be mistaken for a net today. }
    [Test] procedure ClearReleasesManagedString;
    [Test] procedure CopyReleasesIndependently;
    [Test] procedure ScopeExitReleasesManagedReference;
    [Test] procedure DynamicArrayPayloadSurvivesCopyAndClear;
  private
    { Helper for the test above, not a test itself -- see its own comment for why the
      release half needs a scope of its own. }
    procedure CheckDynamicArrayRelease;
  public

    // Value property
    [Test] procedure ValueRaisesWhenNull;
    [Test] procedure SetterMarksHasValueEvenForDefault;

    // Lenient access
    [Test] procedure TryGetValueReportsPresence;
    [Test] procedure ValueOrDefaultReturnsFallback;

    // I-3 : implicit in, explicit out
    [Test] procedure ImplicitFromValueLifts;
    [Test] procedure ImplicitFromNullValueClears;
    [Test] procedure ExplicitOutOfValueUnwraps;
    [Test] procedure ExplicitOutOfNullRaises;

    // I-5 : equality and total ordering (.NET semantics, not SQL)
    [Test] procedure EqualsNullSemantics;
    [Test] procedure EqualsBareValueOverload;
    [Test] procedure CompareToOrdersNullBelowValue;
    [Test] procedure OrderingOperatorsAgreeWithCompareTo;
    [Test] procedure GetHashCodeIsConsistentWithEquals;

    // I-4 : mixed comparison operator shapes resolve and are symmetric
    [Test] procedure MixedEqualityOperatorShapes;
    [Test] procedure NullValueSentinelOperators;

    // I-8 : TNullableComparer as a dictionary key
    [Test] procedure ComparerWorksAsDictionaryKey;

    { I-5 addendum (#41) : ByteBool / WordBool / LongBool treat ANY non-zero as true,
      as Delphi's own `=` does, so the nullable must not disagree with the bare value.
      Equality, ordering and hashing are normalised together. }
    [Test] procedure BoolFamilyComparesAnyNonZeroAsTrue;
    [Test] procedure BoolFamilyNormalisationLeavesOtherTypesAlone;

    { NaN addendum on I-5 (#33). The RTL comparers are not NaN-safe and are not
      consistently unsafe either: on 10.4/11 hashing a NaN raised EInvalidOp and sorting
      a list containing one raised EAccessViolation, while on 12/13 Compare reported NaN
      equal to every number. NaN now has defined equality, hashing and ordering. }
    [Test] procedure NanIsDefinedForEqualityOrderingAndHashing;
    [Test] procedure NanHandlingLeavesOtherTypesAlone;

    { #45. The lazy FFloatKind cache, exercised on a closed instantiation that has never
      been touched before. }
    [Test] procedure FirstNanComparisonOnAColdInstantiationIsCorrect;

    // Named aliases smoke
    [Test] procedure NamedAliasBehavesAsNullable;
  end;

implementation

uses
  System.SysUtils,
  System.Math,
  System.Generics.Collections,
  radNullable;

{ TCounted }

constructor TCounted.Create(ADestroyed: PBoolean);
begin
  inherited Create;
  FDestroyed := ADestroyed;
  if FDestroyed <> nil then
    FDestroyed^ := False;
end;

destructor TCounted.Destroy;
begin
  if FDestroyed <> nil then
    FDestroyed^ := True;
  inherited;
end;

{ TNullableCoreTests }

procedure TNullableCoreTests.FreshValueTypeLocalIsNull;
var
  N: TNullable<Integer>;
begin
  Assert.IsTrue(N.IsNull, 'a freshly declared value-type nullable must read as null (I-1)');
  Assert.IsFalse(N.HasValue);
end;

procedure TNullableCoreTests.FreshManagedTypeLocalIsNull;
var
  N: TNullable<string>;
begin
  Assert.IsTrue(N.IsNull, 'a freshly declared managed-type nullable must read as null (I-1/I-6)');
  Assert.IsFalse(N.HasValue);
end;

procedure TNullableCoreTests.CreateSetsValue;
var
  N: TNullable<Integer>;
begin
  N := TNullable<Integer>.Create(42);
  Assert.IsTrue(N.HasValue);
  Assert.IsFalse(N.IsNull);
  Assert.AreEqual(42, N.Value);
end;

procedure TNullableCoreTests.NullFactoryIsNull;
var
  N: TNullable<Integer>;
begin
  N := TNullable<Integer>.Null;
  Assert.IsTrue(N.IsNull);
  Assert.IsFalse(N.HasValue);
end;

procedure TNullableCoreTests.ClearReturnsToNull;
var
  N: TNullable<Integer>;
begin
  N := TNullable<Integer>.Create(7);
  Assert.IsTrue(N.HasValue);
  N.Clear;
  Assert.IsTrue(N.IsNull);
  Assert.IsFalse(N.HasValue);
end;

procedure TNullableCoreTests.ClearReleasesManagedReference;
var
  N: TNullable<ICounted>;
  LRef: ICounted;
  LDestroyed: Boolean;
begin
  LDestroyed := True; // prove the constructor resets it

  { Assign through a typed interface variable (implicit QueryInterface writes
    straight into LRef -- no lingering interface temporary, which "as ICounted"
    would create and keep alive until method end). Drop LRef so the nullable
    holds the only reference. }
  LRef := TCounted.Create(@LDestroyed);
  N := LRef;
  LRef := nil;

  Assert.IsFalse(LDestroyed, 'reference should be alive while held by the nullable');
  N.Clear;
  Assert.IsTrue(LDestroyed, 'Clear must release the stored managed reference (I-7)');
end;

{ #48. The string counterpart of the test above, which only ever covered an interface T.
  A string has no destructor to observe, so the reference is counted directly.

  Every assertion is RELATIVE to a baseline taken after the lift, never against an
  absolute number. The implicit operator returns a TNullable<string> by value, and how
  long the compiler keeps that temporary alive is not guaranteed to be identical across
  10.4 / 11 / 12 / 13 -- an absolute expectation would be asserting the compiler's
  temporary policy rather than this type's behaviour, and would be flaky for a reason
  having nothing to do with the thing under test. }
procedure TNullableCoreTests.ClearReleasesManagedString;
var
  N: TNullable<string>;
  LText: string;
  LBase: Integer;
begin
  { Built at runtime, not written as a literal: a literal is a constant string whose
    refcount is -1, which would make every assertion below vacuously true. }
  LText := 'payload-' + IntToStr(48);
  Assert.IsTrue(StringRefCount(LText) > 0, 'the probe string must be heap-allocated, or this test asserts nothing');

  N := LText;
  LBase := StringRefCount(LText);
  Assert.IsTrue(LBase >= 2, 'the local and the nullable must each hold a reference');

  N.Clear;
  Assert.AreEqual(NativeInt(LBase - 1), NativeInt(StringRefCount(LText)),
    'Clear must drop exactly the nullable''s reference (I-7)');
  Assert.IsTrue(N.IsNull, 'Clear must leave the nullable null');
  Assert.AreEqual('payload-48', LText, 'the caller''s own string must be untouched');
end;

procedure TNullableCoreTests.CopyReleasesIndependently;
var
  A, B: TNullable<ICounted>;
  LRef: ICounted;
  LDestroyed: Boolean;
  S1, S2: TNullable<string>;
  LText, LSeen: string;
  LBase: Integer;
begin
  { Interface T. Assigned through a typed interface variable and then dropped, the same
    way ClearReleasesManagedReference does it, so the nullable holds the only reference
    before the copy is taken. }
  LDestroyed := True;
  LRef := TCounted.Create(@LDestroyed);
  A := LRef;
  LRef := nil;
  Assert.IsFalse(LDestroyed, 'the nullable should hold the only reference before the copy');

  B := A;
  A.Clear;
  Assert.IsTrue(A.IsNull, 'clearing one copy must clear that copy');
  Assert.IsTrue(B.HasValue, 'clearing one copy must not disturb the other');
  Assert.IsFalse(LDestroyed,
    'the object must survive while the other copy holds it -- a copy that failed to AddRef would have freed it here');

  B.Clear;
  Assert.IsTrue(LDestroyed, 'releasing the LAST copy must destroy the object');

  { String T. Relative to a baseline for the reason given on ClearReleasesManagedString;
    note that `S2 := S1` is a plain record assignment with no operator involved, so that
    step at least introduces no temporary of its own. }
  LText := 'shared-' + IntToStr(48);
  S1 := LText;
  LBase := StringRefCount(LText);

  S2 := S1;
  Assert.AreEqual(NativeInt(LBase + 1), NativeInt(StringRefCount(LText)),
    'a record copy must take its own reference to the payload');

  S1.Clear;
  Assert.AreEqual(NativeInt(LBase), NativeInt(StringRefCount(LText)),
    'clearing one copy must drop exactly one reference');
  Assert.IsTrue(S2.HasValue, 'the surviving copy must still hold a value');

  { Read the survivor into a named local and release it again before the final count.
    MEASURED, not precautionary: passing S2.Value straight to Assert.AreEqual left the
    returned string alive to the end of the routine, and the last assertion then read one
    phantom reference too many (expected 1, got 2). The getter returns a string by value,
    so something has to own it; making that owner explicit is what keeps the final
    measurement about the nullable rather than about temporary lifetime. }
  LSeen := S2.Value;
  Assert.AreEqual(LText, LSeen, 'the surviving copy must still hold the right value');
  LSeen := '';

  S2.Clear;
  Assert.AreEqual(NativeInt(LBase - 1), NativeInt(StringRefCount(LText)),
    'clearing the last copy must drop its reference too, leaving only the caller''s own');
end;

procedure TNullableCoreTests.ScopeExitReleasesManagedReference;
var
  LDestroyed: Boolean;

  { A nested procedure, so the nullable genuinely leaves scope before the outer assertion
    runs. Note there is no Clear call anywhere in here: the release has to come from the
    compiler-generated finalization of the record itself, which is the whole point. }
  procedure HoldThenLeaveScope;
  var
    N: TNullable<ICounted>;
    LRef: ICounted;
  begin
    LRef := TCounted.Create(@LDestroyed);
    N := LRef;
    LRef := nil;
    Assert.IsFalse(LDestroyed, 'the reference must be alive inside the scope holding it');
  end;

begin
  LDestroyed := True; // prove the constructor resets it
  HoldThenLeaveScope;
  Assert.IsTrue(LDestroyed,
    'leaving scope must finalize the record and release its managed value, with no Clear involved');
end;

procedure TNullableCoreTests.DynamicArrayPayloadSurvivesCopyAndClear;
var
  A, B: TNullable<TCoreBytes>;
  LData: TCoreBytes;
begin
  { The third managed shape, and the awkward one to observe: there is no destructor flag
    and DynArrayRefCount is not public (confirmed absent from the 10.4 floor's System
    unit), so the payload is watched through its LENGTH and CONTENTS instead. That is
    also what a consumer would actually notice, which makes it the right assertion rather
    than merely the available one. }
  SetLength(LData, 3);
  LData[0] := 10;
  LData[1] := 20;
  LData[2] := 30;

  A := LData;
  Assert.IsTrue(A.HasValue, 'a dynamic-array payload must lift like any other T');
  Assert.AreEqual(NativeInt(3), NativeInt(Length(A.Value)), 'the length must survive the lift');
  Assert.AreEqual(NativeInt(20), NativeInt(A.Value[1]), 'the contents must survive the lift');

  B := A;
  A.Clear;

  Assert.IsTrue(A.IsNull, 'clearing one copy must clear that copy');
  Assert.IsTrue(B.HasValue, 'clearing one copy must not disturb the other');
  Assert.AreEqual(NativeInt(3), NativeInt(Length(B.Value)), 'the surviving copy must keep its length');
  Assert.AreEqual(NativeInt(30), NativeInt(B.Value[2]), 'the surviving copy must keep its contents');

  B.Clear;
  Assert.IsTrue(B.IsNull, 'clearing the last copy must clear it');

  { The caller's own array outlives both nullables. This is the property someone relies on
    when they pass an array in and keep using their own variable afterwards. }
  Assert.AreEqual(NativeInt(3), NativeInt(Length(LData)), 'the caller''s own array must survive both nullables');
  Assert.AreEqual(NativeInt(10), NativeInt(LData[0]), 'the caller''s own contents must be unaffected');

  { And now the RELEASE half, which the byte array above cannot show. An array of
    interfaces is released element-wise, so a flag flipping is proof the payload was let
    go rather than merely reported as absent. }
  CheckDynamicArrayRelease;
end;

{ Split out so the array local and the nullable can be given their own scope: the release
  assertion has to run after the array variable itself is gone, or the caller's reference
  keeps the element alive and the test proves nothing. }
procedure TNullableCoreTests.CheckDynamicArrayRelease;
var
  N: TNullable<TCoreRefs>;
  LDestroyed: Boolean;

  procedure FillAndHand;
  var
    LRefs: TCoreRefs;
  begin
    SetLength(LRefs, 1);
    LRefs[0] := TCounted.Create(@LDestroyed);
    N := LRefs;
    { Drop the ARRAY reference only. Nilling LRefs[0] here would be wrong and was measured
      to be: a dynamic array is a reference type, so `N := LRefs` shares one array rather
      than copying it, and clearing the element through either variable clears it for both
      -- which destroyed the object before N.Clear was ever reached. This is the one place
      a dynamic-array T genuinely differs from a string T, where assignment is
      copy-on-write and the caller cannot reach in like that. }
    LRefs := nil;
  end;

begin
  LDestroyed := True; // prove the constructor resets it
  FillAndHand;
  Assert.IsFalse(LDestroyed,
    'the nullable must hold the only reference to the array, and the array the only one to its element');

  N.Clear;
  Assert.IsTrue(LDestroyed,
    'clearing a dynamic-array payload must release the array, and with it the elements it owned');
end;

procedure TNullableCoreTests.ValueRaisesWhenNull;
begin
  Assert.WillRaise(
    procedure
    var
      X: Integer;
    begin
      X := TNullable<Integer>.Null.Value;
      Assert.AreEqual(X, X); // silence "assigned and never used"
    end,
    ENullableValueMissing);
end;

procedure TNullableCoreTests.SetterMarksHasValueEvenForDefault;
var
  N: TNullable<Integer>;
begin
  N.Value := 0; // Default(Integer) -- still counts as "has a value"
  Assert.IsTrue(N.HasValue, 'assigning Default(T) must still mark the nullable as having a value');
  Assert.IsFalse(N.IsNull);
end;

procedure TNullableCoreTests.TryGetValueReportsPresence;
var
  N: TNullable<Integer>;
  V: Integer;
begin
  N := TNullable<Integer>.Create(5);
  Assert.IsTrue(N.TryGetValue(V));
  Assert.AreEqual(5, V);

  N := TNullable<Integer>.Null;
  Assert.IsFalse(N.TryGetValue(V));
  Assert.AreEqual(0, V, 'TryGetValue must yield Default(T) when null');
end;

procedure TNullableCoreTests.ValueOrDefaultReturnsFallback;
var
  LNull, LValue: TNullable<Integer>;
begin
  LNull := TNullable<Integer>.Null;
  LValue := TNullable<Integer>.Create(5);

  Assert.AreEqual(0, LNull.ValueOrDefault);
  Assert.AreEqual(99, LNull.ValueOrDefault(99));
  Assert.AreEqual(5, LValue.ValueOrDefault(99));
  { The parameterless overload must also return the VALUE when one is present --
    its has-value branch is a separate path from the arg-taking overload's. }
  Assert.AreEqual(5, LValue.ValueOrDefault);
end;

procedure TNullableCoreTests.ImplicitFromValueLifts;
var
  N: TNullable<Integer>;
begin
  N := 5; // Implicit(T)
  Assert.IsTrue(N.HasValue);
  Assert.AreEqual(5, N.Value);
end;

procedure TNullableCoreTests.ImplicitFromNullValueClears;
var
  N: TNullable<Integer>;
begin
  N := 5;
  N := NullValue; // Implicit(TNullValue)
  Assert.IsTrue(N.IsNull);
end;

procedure TNullableCoreTests.ExplicitOutOfValueUnwraps;
var
  N: TNullable<Integer>;
begin
  N := TNullable<Integer>.Create(5);
  Assert.AreEqual(5, Integer(N)); // Explicit out
end;

procedure TNullableCoreTests.ExplicitOutOfNullRaises;
begin
  Assert.WillRaise(
    procedure
    var
      X: Integer;
    begin
      X := Integer(TNullable<Integer>.Null); // explicit unwrap of null
      Assert.AreEqual(X, X);
    end,
    ENullableValueMissing);
end;

procedure TNullableCoreTests.EqualsNullSemantics;
var
  LNull, LFive, LTen: TNullable<Integer>;
begin
  LNull := TNullable<Integer>.Null;
  LFive := TNullable<Integer>.Create(5);
  LTen := TNullable<Integer>.Create(10);

  Assert.IsTrue(LNull.Equals(TNullable<Integer>.Null), 'two nulls are equal (I-5)');
  Assert.IsFalse(LFive.Equals(LNull), 'a value never equals null');
  Assert.IsTrue(LFive.Equals(TNullable<Integer>.Create(5)));
  Assert.IsFalse(LFive.Equals(LTen));
end;

procedure TNullableCoreTests.EqualsBareValueOverload;
var
  LFive: TNullable<Integer>;
begin
  LFive := TNullable<Integer>.Create(5);
  Assert.IsTrue(LFive.Equals(5));
  Assert.IsFalse(LFive.Equals(6));
  Assert.IsFalse(TNullable<Integer>.Null.Equals(5), 'null never equals a bare value');
end;

procedure TNullableCoreTests.CompareToOrdersNullBelowValue;
var
  LNull, LFive, LTen: TNullable<Integer>;
begin
  LNull := TNullable<Integer>.Null;
  LFive := TNullable<Integer>.Create(5);
  LTen := TNullable<Integer>.Create(10);

  Assert.IsTrue(LNull.CompareTo(LFive) < 0, 'null sorts below every value (I-5)');
  Assert.IsTrue(LFive.CompareTo(LNull) > 0);
  Assert.IsTrue(LNull.CompareTo(TNullable<Integer>.Null) = 0, 'null = null under CompareTo');
  Assert.IsTrue(LFive.CompareTo(LTen) < 0);
  Assert.IsTrue(LTen.CompareTo(LFive) > 0);
  Assert.IsTrue(LFive.CompareTo(TNullable<Integer>.Create(5)) = 0);
end;

procedure TNullableCoreTests.OrderingOperatorsAgreeWithCompareTo;
var
  LNull, LFive, LTen: TNullable<Integer>;
begin
  LNull := TNullable<Integer>.Null;
  LFive := TNullable<Integer>.Create(5);
  LTen := TNullable<Integer>.Create(10);

  Assert.IsTrue(LNull < LFive);
  Assert.IsTrue(LFive > LNull);
  Assert.IsTrue(LNull <= TNullable<Integer>.Null);
  Assert.IsTrue(LFive >= TNullable<Integer>.Create(5));
  Assert.IsTrue(LFive < LTen);
  Assert.IsFalse(LNull > LFive);
end;

procedure TNullableCoreTests.GetHashCodeIsConsistentWithEquals;
var
  LFive: TNullable<Integer>;
begin
  LFive := TNullable<Integer>.Create(5);
  Assert.IsTrue(TNullable<Integer>.Null.GetHashCode = 0, 'null hashes to 0');
  Assert.IsTrue(LFive.GetHashCode = TNullable<Integer>.Create(5).GetHashCode,
    'equal values must hash equal');
end;

procedure TNullableCoreTests.MixedEqualityOperatorShapes;
var
  N: TNullable<Integer>;
begin
  N := TNullable<Integer>.Create(5);

  Assert.IsTrue(N = TNullable<Integer>.Create(5), 'TNullable = TNullable');
  Assert.IsTrue(N = 5, 'TNullable = T');
  Assert.IsTrue(5 = N, 'T = TNullable');
  Assert.IsFalse(N <> 5);
  Assert.IsTrue(N <> 6);
  Assert.IsTrue(6 <> N);
  { The TNullable-vs-TNullable inequality completes the symmetric set I-4
    requires. Every other shape was asserted above; this one was the gap. }
  Assert.IsFalse(N <> TNullable<Integer>.Create(5), 'TNullable <> TNullable (equal)');
  Assert.IsTrue(N <> TNullable<Integer>.Create(6), 'TNullable <> TNullable (unequal)');
  Assert.IsTrue(N <> TNullable<Integer>.Null, 'TNullable <> TNullable (null side)');
end;

procedure TNullableCoreTests.NullValueSentinelOperators;
var
  LNull, LValue: TNullable<Integer>;
begin
  LNull := TNullable<Integer>.Null;
  LValue := TNullable<Integer>.Create(5);

  Assert.IsTrue(LNull = NullValue);
  Assert.IsTrue(NullValue = LNull);
  Assert.IsFalse(LValue = NullValue);
  Assert.IsTrue(LValue <> NullValue);
  Assert.IsTrue(NullValue <> LValue);
end;

procedure TNullableCoreTests.ComparerWorksAsDictionaryKey;
var
  D: TDictionary<TNullable<string>, Integer>;
begin
  D := TDictionary<TNullable<string>, Integer>.Create(TNullableComparer<string>.Create);
  try
    D.Add(TNullable<string>.Create('alpha'), 1);
    D.Add(TNullable<string>.Null, 2);

    // Equal managed-string keys must collide, which the stock byte-wise record
    // comparer would get wrong (I-8).
    Assert.IsTrue(D.ContainsKey(TNullable<string>.Create('alpha')));
    Assert.AreEqual(1, D[TNullable<string>.Create('alpha')]);

    Assert.IsTrue(D.ContainsKey(TNullable<string>.Null));
    Assert.AreEqual(2, D[TNullable<string>.Null]);

    Assert.IsFalse(D.ContainsKey(TNullable<string>.Create('beta')));
  finally
    D.Free;
  end;
end;

procedure TNullableCoreTests.NamedAliasBehavesAsNullable;
var
  N: TNullableInteger;
begin
  N := 5;
  Assert.IsTrue(N.HasValue);
  Assert.AreEqual(5, N.Value);
  N := NullValue;
  Assert.IsTrue(N.IsNull);
end;

{ Builds a "true" with the raw bit pattern 1 rather than the all-bits-set form the
  compiler produces. Written byte-wise through a typed pointer ON PURPOSE: writing
  `LongBool(1)` as a literal lets the compiler fold the later comparison, and a folded
  test reports success whatever the implementation does. That is not hypothetical -- an
  early probe for #31 was misled exactly this way. }
procedure MakeForeignTrue(ADest: Pointer; ASize: Integer);
var
  LRaw: Integer;
begin
  LRaw := 1;
  Move(LRaw, ADest^, ASize);
end;

{ COVERAGE NOTE -- these two tests exercise code that the coverage report shows as
  UNCOVERED, and the report is the thing that is wrong. In Delphi each closed generic is
  separately generated code attributed to the unit that forced its generation, and the
  coverage config narrows measurement to the three shipped units
  (`-u radNullable -u radNullable.Rtti -u radNullable.Info`). `TNullable<LongBool>` and
  friends are instantiated HERE, so their generated bodies are attributed to this test
  unit and filtered out, while `radNullable.pas` declares no extended-Boolean alias and
  therefore has no instantiation of its own that reaches the normalisation path. The
  result is 12 lines in radNullable.pas reading as 0 hits while being fully tested --
  verified by disabling IsBoolFamily and watching BoolFamilyComparesAnyNonZeroAsTrue
  fail. This is the same attribution effect #18 documented, seen from the other side.
  Declaring TNullableByteBool / TNullableWordBool / TNullableLongBool would move the
  attribution into radNullable.pas and close the gap, but that is a public API decision
  rather than a test change -- see issue #42. }

procedure TNullableCoreTests.BoolFamilyComparesAnyNonZeroAsTrue;
var
  LByteC, LByteF: ByteBool;
  LWordC, LWordF: WordBool;
  LLongC, LLongF: LongBool;

  procedure CheckLong(const AName: string; const ACanonical, AForeign: LongBool);
  var
    A, B: TNullable<LongBool>;
    LDict: TDictionary<TNullable<LongBool>, Integer>;
  begin
    A := ACanonical;
    B := AForeign;
    Assert.IsTrue(A.Equals(B), AName + ': two non-zero values must be Equals');
    Assert.IsTrue(A.Equals(AForeign), AName + ': the Equals(T) overload must agree');
    Assert.IsTrue(A = B, AName + ': the equality operator must agree');
    Assert.IsFalse(A <> B, AName + ': the inequality operator must agree');
    Assert.AreEqual(0, A.CompareTo(B), AName + ': two non-zero values must compare equal');
    Assert.AreEqual(A.GetHashCode, B.GetHashCode, AName + ': equal values must hash equal');

    LDict := TDictionary<TNullable<LongBool>, Integer>.Create(
      TNullableComparer<LongBool>.DefaultEquality);
    try
      LDict.Add(A, 1);
      Assert.IsTrue(LDict.ContainsKey(B), AName + ': a semantically equal key must be found');
    finally
      LDict.Free;
    end;
  end;

  procedure CheckOrdering(const ATrue, AFalse: LongBool);
  var
    T, F, LNull: TNullable<LongBool>;
  begin
    T := ATrue;
    F := AFalse;
    LNull := NullValue;
    Assert.IsTrue(F.CompareTo(T) < 0, 'False must sort below True');
    Assert.IsTrue(T.CompareTo(F) > 0, 'True must sort above False');
    Assert.IsFalse(T.Equals(F), 'True must not equal False');
    // The null axis is untouched by the value-axis normalisation.
    Assert.IsTrue(LNull.CompareTo(F) < 0, 'null must still sort below False');
    Assert.IsTrue(F.CompareTo(LNull) > 0, 'False must still sort above null');
    Assert.IsFalse(F.Equals(LNull), 'a value must still not equal null');
  end;

var
  LFalse: LongBool;
begin
  LByteC := True;  MakeForeignTrue(@LByteF, SizeOf(ByteBool));
  LWordC := True;  MakeForeignTrue(@LWordF, SizeOf(WordBool));
  LLongC := True;  MakeForeignTrue(@LLongF, SizeOf(LongBool));

  { Confirm the operands really do differ in representation, or the rest of this test
    would be asserting nothing. }
  Assert.AreNotEqual(PByte(@LByteC)^, PByte(@LByteF)^, 'ByteBool operands must differ bitwise');
  Assert.AreNotEqual(PWord(@LWordC)^, PWord(@LWordF)^, 'WordBool operands must differ bitwise');
  Assert.AreNotEqual(PCardinal(@LLongC)^, PCardinal(@LLongF)^, 'LongBool operands must differ bitwise');

  CheckLong('LongBool', LLongC, LLongF);

  { ByteBool and WordBool go through the same generic code, so one full surface sweep on
    LongBool plus an equality/hash check here is enough to prove each instantiation is
    generated correctly without restating every assertion three times. }
  Assert.IsTrue(TNullable<ByteBool>.Create(LByteC).Equals(LByteF), 'ByteBool must normalise');
  Assert.AreEqual(TNullable<ByteBool>.Create(LByteC).GetHashCode,
                  TNullable<ByteBool>.Create(LByteF).GetHashCode, 'ByteBool must hash alike');
  Assert.IsTrue(TNullable<WordBool>.Create(LWordC).Equals(LWordF), 'WordBool must normalise');
  Assert.AreEqual(TNullable<WordBool>.Create(LWordC).GetHashCode,
                  TNullable<WordBool>.Create(LWordF).GetHashCode, 'WordBool must hash alike');

  LFalse := False;
  CheckOrdering(LLongC, LFalse);
end;

procedure TNullableCoreTests.BoolFamilyNormalisationLeavesOtherTypesAlone;
var
  LB1, LB2: TNullable<Boolean>;
  LI1, LI2: TNullable<Integer>;
  LS1, LS2: TNullable<string>;
begin
  { Plain Boolean is excluded by design: its range is 0..1, so a value outside it is
    undefined rather than another spelling of true, and Delphi's `=` on Boolean compares
    ordinals. Ordinary behaviour must be untouched. }
  LB1 := True;
  LB2 := True;
  Assert.IsTrue(LB1.Equals(LB2), 'Boolean True must equal Boolean True');
  Assert.AreEqual(LB1.GetHashCode, LB2.GetHashCode, 'equal Booleans must hash equal');
  LB2 := False;
  Assert.IsFalse(LB1.Equals(LB2), 'Boolean True must not equal False');
  Assert.IsTrue(LB2.CompareTo(LB1) < 0, 'Boolean False must sort below True');

  { And a couple of unrelated types, to prove the new branch is not swallowing them. }
  LI1 := 5; LI2 := 5;
  Assert.IsTrue(LI1.Equals(LI2), 'Integer equality must be unaffected');
  LI2 := 6;
  Assert.IsFalse(LI1.Equals(LI2), 'Integer inequality must be unaffected');
  Assert.IsTrue(LI1.CompareTo(LI2) < 0, 'Integer ordering must be unaffected');

  LS1 := 'alpha'; LS2 := 'alpha';
  Assert.IsTrue(LS1.Equals(LS2), 'string equality must be unaffected');
  Assert.AreEqual(LS1.GetHashCode, LS2.GetHashCode, 'equal strings must hash equal');
  LS2 := 'beta';
  Assert.IsFalse(LS1.Equals(LS2), 'string inequality must be unaffected');
end;

{ Builds a second, DIFFERENT NaN bit pattern -- a quiet NaN carrying payload 1 -- so
  "all NaNs hash alike" is actually tested rather than restated. Written through a
  typed pointer at runtime: NaN has many representations, and comparing one constant
  against itself would prove nothing about the others. }
function OtherNan: Double;
var
  LBits: UInt64;
begin
  LBits := UInt64($7FF8000000000001);
  Move(LBits, Result, SizeOf(Double));
end;

procedure TNullableCoreTests.NanIsDefinedForEqualityOrderingAndHashing;
var
  LNanA, LNanB, LNum: Double;
  A, B, LV, LNull: TNullable<Double>;
  LSingleA, LSingleB: Single;
  LDtA, LDtB: TDateTime;
  LExtA, LExtB: Extended;
  LDict: TDictionary<TNullable<Double>, Integer>;
  LList: TList<TNullable<Double>>;
begin
  LNanA := NaN;
  LNanB := OtherNan;
  LNum := 1.0;
  Assert.IsTrue(IsNan(LNanA) and IsNan(LNanB), 'both operands must really be NaN');
  Assert.AreNotEqual(PUInt64(@LNanA)^, PUInt64(@LNanB)^, 'the two NaNs must differ bitwise, or this test is vacuous');

  A := LNanA;
  B := LNanB;
  LV := LNum;
  LNull := NullValue;

  // Equality: NaN equals NaN -- including a different representation of it.
  Assert.IsTrue(A.Equals(B), 'two NaNs must be Equals (I-5 NaN addendum)');
  Assert.IsTrue(A.Equals(LNanB), 'the Equals(T) overload must agree');
  Assert.IsTrue(A = B, 'the equality operator must agree');
  Assert.IsFalse(A.Equals(LV), 'NaN must not equal a number');
  Assert.IsFalse(LV.Equals(A), 'a number must not equal NaN');

  // Hashing: consistent with that equality, which is what makes keying work.
  Assert.AreEqual(A.GetHashCode, B.GetHashCode, 'all NaNs must hash alike');

  // Ordering: null < NaN < every number, and two NaNs compare equal.
  Assert.AreEqual(0, A.CompareTo(B), 'two NaNs must compare equal');
  Assert.IsTrue(A.CompareTo(LV) < 0, 'NaN must sort below a number');
  Assert.IsTrue(LV.CompareTo(A) > 0, 'a number must sort above NaN');
  Assert.IsTrue(LNull.CompareTo(A) < 0, 'null must still sort below NaN');
  Assert.IsTrue(A.CompareTo(LNull) > 0, 'NaN must sort above null');
  Assert.IsFalse(A.Equals(LNull), 'NaN must not equal null');

  { The dictionary case the ticket was filed for. On 10.4/11 this raised EInvalidOp from
    inside ContainsKey; on 12/13 it silently missed. Looked up with the OTHER NaN pattern
    so it exercises equality rather than bit identity. }
  LDict := TDictionary<TNullable<Double>, Integer>.Create(NullableDoubleComparer);
  try
    LDict.Add(A, 1);
    Assert.IsTrue(LDict.ContainsKey(B), 'a NaN key must be found again');
  finally
    LDict.Free;
  end;

  { Sorting raised EAccessViolation on 10.4/11. Assert the resulting ORDER, not just that
    it did not raise -- on 12/13 it never raised, it just produced nonsense. }
  LList := TList<TNullable<Double>>.Create(TNullableComparer<Double>.DefaultOrdering);
  try
    LList.Add(LV);
    LList.Add(A);
    LList.Add(LNull);
    LList.Sort;
    Assert.IsTrue(LList[0].IsNull, 'null must sort first');
    Assert.IsTrue(LList[1].HasValue and IsNan(LList[1].Value), 'NaN must sort second');
    Assert.IsTrue(LList[2].HasValue and (LList[2].Value = 1.0), 'the number must sort last');
  finally
    LList.Free;
  end;

  // Single is a separate instantiation, so prove it rather than assume it.
  LSingleA := NaN;
  LSingleB := NaN;
  Assert.IsTrue(TNullable<Single>.Create(LSingleA).Equals(TNullable<Single>.Create(LSingleB)),
    'Single NaN must behave the same way');

  { A float ALIAS, which is what proves the detection is keyed on the float KIND rather
    than a hardcoded list of Single/Double/Extended. TDateTime is ftDouble. }
  LDtA := NaN;
  LDtB := NaN;
  Assert.IsTrue(TNullable<TDateTime>.Create(LDtA).Equals(TNullable<TDateTime>.Create(LDtB)),
    'a float alias such as TDateTime must be covered too');

  { Extended earns its own assertion: resolving the Extended overload of IsNan inside a
    generic method is what raised the compiler internal error this fix had to work around,
    so the path is worth exercising rather than assuming. Note it only reaches the
    ftExtended arm on Win32 -- on Win64 Extended IS Double, so that arm reads as uncovered
    in the Win64-only coverage run. }
  LExtA := NaN;
  LExtB := NaN;
  Assert.IsTrue(TNullable<Extended>.Create(LExtA).Equals(TNullable<Extended>.Create(LExtB)),
    'Extended NaN must behave the same way');

  { The non-float guard, asserted directly. TFloatSupport is internal but interface-
    declared (the compiler forced it there), and the guard is otherwise unreachable
    because every caller short-circuits on IsNanCapable first -- so without this the
    branch is dead code that nothing proves correct. }
  Assert.IsFalse(TFloatSupport.IsNanAt(@LNanA, 0), 'a kind of 0 means "cannot be NaN"');
  Assert.IsFalse(TFloatSupport.IsNanAt(@LNanA, -1), 'a negative kind means "not a float"');
end;

procedure TNullableCoreTests.NanHandlingLeavesOtherTypesAlone;
var
  D1, D2: TNullable<Double>;
  C1, C2: TNullable<Currency>;
  I1, I2: TNullable<Integer>;
begin
  // Ordinary floats must be untouched: the NaN branch only fires for an actual NaN.
  D1 := 1.5;
  D2 := 1.5;
  Assert.IsTrue(D1.Equals(D2), 'equal Doubles must still be Equals');
  Assert.AreEqual(D1.GetHashCode, D2.GetHashCode, 'equal Doubles must still hash equal');
  D2 := 2.5;
  Assert.IsFalse(D1.Equals(D2), 'unequal Doubles must still differ');
  Assert.IsTrue(D1.CompareTo(D2) < 0, 'Double ordering must be unchanged');

  { Currency is tkFloat but FIXED-POINT -- ftCurr -- so it has no NaN and must keep
    delegating straight to the RTL comparers. }
  C1 := 1.25;
  C2 := 1.25;
  Assert.IsTrue(C1.Equals(C2), 'equal Currency values must still be Equals');
  Assert.AreEqual(C1.GetHashCode, C2.GetHashCode, 'equal Currency values must still hash equal');
  C2 := 2.50;
  Assert.IsTrue(C1.CompareTo(C2) < 0, 'Currency ordering must be unchanged');

  I1 := 5;
  I2 := 6;
  Assert.IsTrue(I1.CompareTo(I2) < 0, 'a non-float type must be unaffected');
  Assert.IsFalse(I1.Equals(I2), 'a non-float type must be unaffected');
end;

{ #45. ValueIsNan is private, so its cold-call behaviour cannot be asserted directly; this
  is the closest the public surface gets. TColdFloat is touched by nothing else, so
  FFloatKind for this closed instantiation is still 0 when the first comparison below
  runs, and every NaN rule has to come out right on that very first call with no warm-up.

  Be clear about what this does and does not prove. It does NOT discriminate between
  guarding ValueIsNan and leaving the precondition to its callers -- both pass, because
  the call sites consult IsNanCapable first either way and IsNanAt is total regardless.
  What it pins is that the lazy cache is correct on first use, which is the property the
  whole FFloatKind scheme rests on and which nothing else in the suite tests cold. }
procedure TNullableCoreTests.FirstNanComparisonOnAColdInstantiationIsCorrect;
var
  LNanA, LNanB, LNum: TColdFloat;
  A, B, LV, LNull: TNullable<TColdFloat>;
  LDict: TDictionary<TNullable<TColdFloat>, Integer>;
begin
  LNanA := NaN;
  LNanB := OtherNan;
  LNum := 2.5;
  Assert.AreNotEqual(PUInt64(@LNanA)^, PUInt64(@LNanB)^, 'the two NaNs must differ bitwise, or this test is vacuous');

  A := LNanA;
  B := LNanB;
  LV := LNum;
  LNull := NullValue;

  { Equality, hashing and ordering all on the first contact with this instantiation. }
  Assert.IsTrue(A.Equals(B), 'a cold instantiation must get NaN equality right on the first call');
  Assert.AreEqual(A.GetHashCode, B.GetHashCode, 'all NaNs must hash alike from cold');
  Assert.AreEqual(0, A.CompareTo(B), 'two NaNs must compare equal from cold');
  Assert.IsTrue(A.CompareTo(LV) < 0, 'NaN must sort below a number from cold');
  Assert.IsTrue(LNull.CompareTo(A) < 0, 'null must still sort below NaN from cold');
  Assert.IsFalse(A.Equals(LV), 'NaN must not equal a number from cold');

  LDict := TDictionary<TNullable<TColdFloat>, Integer>.Create(TNullableComparer<TColdFloat>.DefaultEquality);
  try
    LDict.Add(A, 1);
    Assert.IsTrue(LDict.ContainsKey(B), 'a NaN key must be found again on a cold instantiation');
  finally
    LDict.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TNullableCoreTests);

end.
