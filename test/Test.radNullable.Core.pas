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

    // Named aliases smoke
    [Test] procedure NamedAliasBehavesAsNullable;
  end;

implementation

uses
  System.SysUtils,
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

initialization
  TDUnitX.RegisterTestFixture(TNullableCoreTests);

end.
