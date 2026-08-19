unit Test.radNullable.TriStateRtti;

(*
  Coverage for the TTriState<T> support in the TNullableRtti bridge
  (radNullable.Rtti.pas) -- recognition, per-instance state read/write, and the
  omit / null / value JSON contract. Ticket #2.
*)

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTriStateRttiTests = class
  public
    // Recognition (I-12 style: name + shape), accepting tkMRecord
    [Test] procedure IsTriStateRecognisesAndRejects;
    [Test] procedure GetTriStateValueTypeReturnsInner;
    [Test] procedure TriStateIsNotANullable;

    // Per-instance state
    [Test] procedure PresenceReadsAllThreeStates;
    [Test] procedure TryGetTriStateValueOnlyInValueState;

    // Writers
    [Test] procedure SettersMoveBetweenStates;
    [Test] procedure SetTriStateValueCasts;

    // JSON contract
    [Test] procedure TriStateToJSONOmitsNullEmitsValue;
    [Test] procedure TriStateFromJSONMapsAbsentNullValue;
  end;

implementation

uses
  System.SysUtils,
  System.TypInfo,
  System.Rtti,
  System.JSON,
  radNullable,
  radNullable.Rtti;

type
  { Right shape, wrong name -- must be rejected on the name check. }
  TFakeTriState = record
    FNullable: TNullable<Integer>;
    FIsSet: Boolean;
  end;

{ TTriStateRttiTests }

procedure TTriStateRttiTests.IsTriStateRecognisesAndRejects;
begin
  Assert.IsTrue(TNullableRtti.IsTriState(TypeInfo(TTriState<Integer>)));
  Assert.IsFalse(TNullableRtti.IsTriState(TypeInfo(Integer)), 'a plain type is not a tri-state');
  Assert.IsFalse(TNullableRtti.IsTriState(TypeInfo(TNullable<Integer>)), 'a nullable is not a tri-state');
  Assert.IsFalse(TNullableRtti.IsTriState(TypeInfo(TFakeTriState)),
    'a same-shaped record with a different name must be rejected');
end;

procedure TTriStateRttiTests.GetTriStateValueTypeReturnsInner;
begin
  Assert.IsTrue(TNullableRtti.GetTriStateValueType(TypeInfo(TTriState<Integer>)) = TypeInfo(Integer));
  Assert.IsTrue(TNullableRtti.GetTriStateValueType(TypeInfo(Integer)) = nil);
end;

procedure TTriStateRttiTests.TriStateIsNotANullable;
begin
  // No cross-contamination between the two descriptors.
  Assert.IsFalse(TNullableRtti.IsNullable(TypeInfo(TTriState<Integer>)));
  Assert.IsFalse(TNullableRtti.IsTriState(TypeInfo(TNullable<Integer>)));
end;

procedure TTriStateRttiTests.PresenceReadsAllThreeStates;
var
  O: TTriState<Integer>;
begin
  O := TTriState<Integer>.Unset;
  Assert.IsTrue(TNullableRtti.Presence(TypeInfo(TTriState<Integer>), @O) = tspUnset);

  O := TTriState<Integer>.Null;
  Assert.IsTrue(TNullableRtti.Presence(TypeInfo(TTriState<Integer>), @O) = tspNull);

  O := 5;
  Assert.IsTrue(TNullableRtti.Presence(TypeInfo(TTriState<Integer>), @O) = tspValue);
end;

procedure TTriStateRttiTests.TryGetTriStateValueOnlyInValueState;
var
  O: TTriState<Integer>;
  V: TValue;
begin
  O := 42;
  Assert.IsTrue(TNullableRtti.TryGetTriStateValue(TypeInfo(TTriState<Integer>), @O, V));
  Assert.AreEqual(42, V.AsInteger);

  O := TTriState<Integer>.Null;
  Assert.IsFalse(TNullableRtti.TryGetTriStateValue(TypeInfo(TTriState<Integer>), @O, V));

  O := TTriState<Integer>.Unset;
  Assert.IsFalse(TNullableRtti.TryGetTriStateValue(TypeInfo(TTriState<Integer>), @O, V));
end;

procedure TTriStateRttiTests.SettersMoveBetweenStates;
var
  O: TTriState<Integer>;
begin
  TNullableRtti.SetTriStateValue(TypeInfo(TTriState<Integer>), @O, TValue.From<Integer>(9));
  Assert.IsTrue(O.HasValue);
  Assert.AreEqual(9, O.Value);

  TNullableRtti.SetTriStateNull(TypeInfo(TTriState<Integer>), @O);
  Assert.IsTrue(O.IsNull);

  TNullableRtti.SetTriStateUnset(TypeInfo(TTriState<Integer>), @O);
  Assert.IsTrue(O.IsUnset);
end;

procedure TTriStateRttiTests.SetTriStateValueCasts;
var
  O: TTriState<Integer>;
begin
  // A wider Int64 (e.g. from a JSON parser) must cast into TTriState<Integer>.
  TNullableRtti.SetTriStateValue(TypeInfo(TTriState<Integer>), @O, TValue.From<Int64>(123));
  Assert.IsTrue(O.HasValue);
  Assert.AreEqual(123, O.Value);
end;

procedure TTriStateRttiTests.TriStateToJSONOmitsNullEmitsValue;
var
  O: TTriState<Integer>;
  J: TJSONValue;
begin
  // Unset -> caller omits (Result False, no JSON allocated).
  O := TTriState<Integer>.Unset;
  Assert.IsFalse(TNullableRtti.TriStateToJSON(TypeInfo(TTriState<Integer>), @O, J), 'Unset must signal omit');
  Assert.IsFalse(Assigned(J));

  // Null -> emit JSON null.
  O := TTriState<Integer>.Null;
  Assert.IsTrue(TNullableRtti.TriStateToJSON(TypeInfo(TTriState<Integer>), @O, J));
  try
    Assert.IsTrue(J is TJSONNull);
  finally
    J.Free;
  end;

  // Value -> emit the encoded value.
  O := 42;
  Assert.IsTrue(TNullableRtti.TriStateToJSON(TypeInfo(TTriState<Integer>), @O, J));
  try
    Assert.AreEqual(Int64(42), (J as TJSONNumber).AsInt64);
  finally
    J.Free;
  end;
end;

procedure TTriStateRttiTests.TriStateFromJSONMapsAbsentNullValue;
var
  O: TTriState<Integer>;
  LNull: TJSONNull;
  LNum: TJSONNumber;
begin
  // nil (property absent) -> Unset.
  O := 5;
  TNullableRtti.TriStateFromJSON(TypeInfo(TTriState<Integer>), @O, nil);
  Assert.IsTrue(O.IsUnset);

  // TJSONNull -> Null.
  LNull := TJSONNull.Create;
  try
    TNullableRtti.TriStateFromJSON(TypeInfo(TTriState<Integer>), @O, LNull);
  finally
    LNull.Free;
  end;
  Assert.IsTrue(O.IsNull);

  // value -> Value.
  LNum := TJSONNumber.Create(7);
  try
    TNullableRtti.TriStateFromJSON(TypeInfo(TTriState<Integer>), @O, LNum);
  finally
    LNum.Free;
  end;
  Assert.IsTrue(O.HasValue);
  Assert.AreEqual(7, O.Value);
end;

initialization
  TDUnitX.RegisterTestFixture(TTriStateRttiTests);

end.
