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

    { #24. The writers replaced the whole nested TNullable via TRttiField.SetValue, which
      on 10.4 and 11 byte-copies a tkMRecord destination instead of treating it as managed
      -- so the previous value was never released and every reference accumulated. The
      resulting STATE was correct throughout, which is why the existing tests above never
      saw it: only a release count can. }
    [Test] procedure WritersReleaseThePreviousManagedValue;
    [Test] procedure RepeatedReplacementAccumulatesNoReference;
    [Test] procedure WritersReleaseThePreviousString;
    [Test] procedure TwoStateWritersStillBehave;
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

  { A counted interface whose destructor increments a module-level total, so a test can
    count RELEASES rather than inspect state. #24 was invisible to every state assertion:
    the field read back as Null or Unset exactly as it should, while the object it used
    to hold stayed alive. }
  ICounted = interface
    ['{7A1C9E52-3F84-4C21-9B0D-5E6677889900}']
  end;

  TCounted = class(TInterfacedObject, ICounted)
  public
    destructor Destroy; override;
  end;

var
  GDestroyed: Integer;

destructor TCounted.Destroy;
begin
  Inc(GDestroyed);
  inherited;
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

procedure TTriStateRttiTests.WritersReleaseThePreviousManagedValue;
var
  LInfo: Pointer;

  { Puts one counted object in the field, drops every other reference so the field holds
    the only one, runs the transition, and reports how many objects it released. Each
    case starts fresh, so one writer's leak cannot be masked by another's release -- the
    ticket's single aggregate count could not tell the writers apart. }
  function Released(const ATransition: TProc<Pointer>): Integer;
  var
    LField: TTriState<ICounted>;
    LRef: ICounted;
  begin
    GDestroyed := 0;
    LRef := TCounted.Create;
    LField := LRef;
    LRef := nil;
    ATransition(@LField);
    Result := GDestroyed;
  end;

begin
  LInfo := TypeInfo(TTriState<ICounted>);

  Assert.AreEqual(1, Released(procedure(P: Pointer) begin TNullableRtti.SetTriStateNull(LInfo, P) end),
    'value -> Null must release the previous value');
  Assert.AreEqual(1, Released(procedure(P: Pointer) begin TNullableRtti.SetTriStateUnset(LInfo, P) end),
    'value -> Unset must release the previous value');
  Assert.AreEqual(1, Released(procedure(P: Pointer)
    begin TNullableRtti.SetTriStateValue(LInfo, P, TValue.From<ICounted>(TCounted.Create)) end),
    'value -> value must release the one being replaced');
  Assert.AreEqual(1, Released(procedure(P: Pointer) begin TNullableRtti.TriStateFromJSON(LInfo, P, nil) end),
    'the JSON convenience path must release it too');

  // The record's own Clear always worked; kept as the control that the harness is sound.
  Assert.AreEqual(1, Released(procedure(P: Pointer) begin TTriState<ICounted>(P^).Clear end),
    'the control (record Clear) must release the previous value');
end;

procedure TTriStateRttiTests.RepeatedReplacementAccumulatesNoReference;
var
  LField: TTriState<ICounted>;
  LRef: ICounted;
  I: Integer;
begin
  { One leak per write is the shape of this defect, so a single transition understates it.
    Before the fix this released NONE of the five on 10.4 and 11. }
  GDestroyed := 0;
  LRef := TCounted.Create;
  LField := LRef;
  LRef := nil;

  for I := 1 to 5 do
    TNullableRtti.SetTriStateValue(TypeInfo(TTriState<ICounted>), @LField,
      TValue.From<ICounted>(TCounted.Create));

  Assert.AreEqual(5, GDestroyed, 'each replacement must release its predecessor, with no accumulation');
  Assert.IsTrue(LField.HasValue, 'the field must still hold the most recent value');
end;

procedure TTriStateRttiTests.WritersReleaseThePreviousString;
var
  LField: TTriState<string>;
  LShared: string;
begin
  { A string needs a REFCOUNT check, not a value check: byte-copying a null nullable over
    the field zeroes the pointer, so the field reads back empty either way -- the leak is
    the refcount that was never decremented. Built at runtime because a literal is a
    constant string with refcount -1, which would make this assert nothing. }
  LShared := 'tri-state shared text ' + IntToStr(GDestroyed);
  Assert.AreEqual(1, StringRefCount(LShared), 'the operand must be a heap string, not a literal');

  LField := LShared;
  Assert.AreEqual(2, StringRefCount(LShared), 'the field must now hold a second reference');

  TNullableRtti.SetTriStateNull(TypeInfo(TTriState<string>), @LField);
  Assert.AreEqual(1, StringRefCount(LShared), 'value -> Null must release the string reference');

  LField := LShared;
  TNullableRtti.SetTriStateUnset(TypeInfo(TTriState<string>), @LField);
  Assert.AreEqual(1, StringRefCount(LShared), 'value -> Unset must release the string reference');

  LField := LShared;
  TNullableRtti.SetTriStateValue(TypeInfo(TTriState<string>), @LField, TValue.From<string>('replacement'));
  Assert.AreEqual(1, StringRefCount(LShared), 'value -> value must release the string being replaced');
  Assert.AreEqual('replacement', LField.Value, 'and must store the new one');
end;

procedure TTriStateRttiTests.TwoStateWritersStillBehave;
var
  LNullable: TNullable<ICounted>;
  LRef: ICounted;
  LStr: TNullable<string>;
  LShared: string;
begin
  { The fix routes the tri-state writers THROUGH these, so a regression here would be
    mistaken for a tri-state problem. They were already correct -- SetInstanceNull writes
    the inner field rather than replacing a record -- and must stay that way. }
  GDestroyed := 0;
  LRef := TCounted.Create;
  LNullable := LRef;
  LRef := nil;
  TNullableRtti.SetInstanceNull(TypeInfo(TNullable<ICounted>), @LNullable);
  Assert.AreEqual(1, GDestroyed, 'the two-state SetInstanceNull must still release (I-7)');
  Assert.IsTrue(LNullable.IsNull, 'and must still leave the nullable null');

  LShared := 'two-state shared text ' + IntToStr(GDestroyed);
  LStr := LShared;
  Assert.AreEqual(2, StringRefCount(LShared), 'the nullable must hold a reference');
  TNullableRtti.SetInstanceValue(TypeInfo(TNullable<string>), @LStr, TValue.From<string>('other'));
  Assert.AreEqual(1, StringRefCount(LShared), 'the two-state SetInstanceValue must release the replaced string');
  Assert.AreEqual('other', LStr.Value, 'and must store the new value');
end;

initialization
  TDUnitX.RegisterTestFixture(TTriStateRttiTests);

end.
