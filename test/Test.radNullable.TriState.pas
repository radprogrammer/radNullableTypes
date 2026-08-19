unit Test.radNullable.TriState;

(*
  Coverage for TTriState<T> (radNullable.pas) -- the three-state (Unset / Null /
  Value) presence type composed over TNullable<T>. See design-invariant I-13.
*)

interface

uses
  DUnitX.TestFramework;

type
  ITriCounted = interface
    ['{7C2E1A94-6B3D-4E58-9F10-A1B2C3D4E5F6}']
  end;

  TTriCounted = class(TInterfacedObject, ITriCounted)
  private
    FDestroyed: PBoolean;
  public
    constructor Create(ADestroyed: PBoolean);
    destructor Destroy; override;
  end;

  [TestFixture]
  TTriStateTests = class
  public
    // I-1 : Initialize -- a freshly declared local reads as Unset
    [Test] procedure FreshValueLocalIsUnset;
    [Test] procedure FreshManagedLocalIsUnset;

    // The three states are distinct and mutually exclusive
    [Test] procedure ValueStateFlags;
    [Test] procedure NullStateFlags;
    [Test] procedure UnsetStateFlags;

    // Assignment paths (I-13 state mapping)
    [Test] procedure ImplicitFromValueIsValue;
    [Test] procedure ImplicitFromNullValueIsNull;
    [Test] procedure SetValuePropertyMovesToValue;

    // Transitions
    [Test] procedure ClearReturnsToUnset;
    [Test] procedure ClearReleasesManagedReference;

    // Value access
    [Test] procedure ValueRaisesWhenUnset;
    [Test] procedure ValueRaisesWhenNull;
    [Test] procedure ValueOrDefaultAcrossStates;

    // Composition surface
    [Test] procedure NullablePropertyReflectsInnerState;
    [Test] procedure NamedAliasBehaves;
  end;

implementation

uses
  System.SysUtils,
  radNullable;

{ TTriCounted }

constructor TTriCounted.Create(ADestroyed: PBoolean);
begin
  inherited Create;
  FDestroyed := ADestroyed;
  if FDestroyed <> nil then
    FDestroyed^ := False;
end;

destructor TTriCounted.Destroy;
begin
  if FDestroyed <> nil then
    FDestroyed^ := True;
  inherited;
end;

{ TTriStateTests }

procedure TTriStateTests.FreshValueLocalIsUnset;
var
  O: TTriState<Integer>;
begin
  Assert.IsTrue(O.IsUnset, 'a freshly declared TTriState must read as Unset (I-1)');
  Assert.IsFalse(O.IsSet);
  Assert.IsFalse(O.IsNull);
  Assert.IsFalse(O.HasValue);
end;

procedure TTriStateTests.FreshManagedLocalIsUnset;
var
  O: TTriState<string>;
begin
  Assert.IsTrue(O.IsUnset, 'a freshly declared managed-T TTriState must read as Unset');
  Assert.IsFalse(O.IsSet);
end;

procedure TTriStateTests.ValueStateFlags;
var
  O: TTriState<Integer>;
begin
  O := TTriState<Integer>.Create(42);
  Assert.IsTrue(O.IsSet);
  Assert.IsTrue(O.HasValue);
  Assert.IsFalse(O.IsNull);
  Assert.IsFalse(O.IsUnset);
  Assert.AreEqual(42, O.Value);
end;

procedure TTriStateTests.NullStateFlags;
var
  O: TTriState<Integer>;
begin
  O := TTriState<Integer>.Null;
  Assert.IsTrue(O.IsSet, 'Null is present in the payload');
  Assert.IsTrue(O.IsNull);
  Assert.IsFalse(O.HasValue);
  Assert.IsFalse(O.IsUnset);
end;

procedure TTriStateTests.UnsetStateFlags;
var
  O: TTriState<Integer>;
begin
  O := TTriState<Integer>.Create(1);
  O := TTriState<Integer>.Unset;
  Assert.IsTrue(O.IsUnset);
  Assert.IsFalse(O.IsSet);
  Assert.IsFalse(O.IsNull);
  Assert.IsFalse(O.HasValue);
end;

procedure TTriStateTests.ImplicitFromValueIsValue;
var
  O: TTriState<Integer>;
begin
  O := 5; // Implicit(T)
  Assert.IsTrue(O.HasValue);
  Assert.AreEqual(5, O.Value);
end;

procedure TTriStateTests.ImplicitFromNullValueIsNull;
var
  O: TTriState<Integer>;
begin
  O := NullValue; // Implicit(TNullValue) -> Null, NOT Unset
  Assert.IsTrue(O.IsNull);
  Assert.IsTrue(O.IsSet);
  Assert.IsFalse(O.IsUnset);
end;

procedure TTriStateTests.SetValuePropertyMovesToValue;
var
  O: TTriState<Integer>;
begin
  O.Value := 0; // Default(T) still counts as a value
  Assert.IsTrue(O.HasValue);
  Assert.IsFalse(O.IsUnset);
end;

procedure TTriStateTests.ClearReturnsToUnset;
var
  O: TTriState<Integer>;
begin
  O := 9;
  O.Clear;
  Assert.IsTrue(O.IsUnset);
  Assert.IsFalse(O.IsSet);
end;

procedure TTriStateTests.ClearReleasesManagedReference;
var
  O: TTriState<ITriCounted>;
  LRef: ITriCounted;
  LDestroyed: Boolean;
begin
  LDestroyed := True;
  LRef := TTriCounted.Create(@LDestroyed);
  O := LRef;       // Value state; nullable now holds a reference too
  LRef := nil;     // leave the tri-state holding the only reference
  Assert.IsFalse(LDestroyed, 'reference should be alive while held');
  O.Clear;
  Assert.IsTrue(LDestroyed, 'Clear must release the stored managed reference');
end;

procedure TTriStateTests.ValueRaisesWhenUnset;
begin
  Assert.WillRaise(
    procedure
    var
      X: Integer;
    begin
      X := TTriState<Integer>.Unset.Value;
      Assert.AreEqual(X, X);
    end,
    ENullableValueMissing);
end;

procedure TTriStateTests.ValueRaisesWhenNull;
begin
  Assert.WillRaise(
    procedure
    var
      X: Integer;
    begin
      X := TTriState<Integer>.Null.Value;
      Assert.AreEqual(X, X);
    end,
    ENullableValueMissing);
end;

procedure TTriStateTests.ValueOrDefaultAcrossStates;
begin
  Assert.AreEqual(0,  TTriState<Integer>.Unset.ValueOrDefault, 'Unset -> Default');
  Assert.AreEqual(0,  TTriState<Integer>.Null.ValueOrDefault, 'Null -> Default');
  Assert.AreEqual(7,  TTriState<Integer>.Create(7).ValueOrDefault);
  Assert.AreEqual(99, TTriState<Integer>.Unset.ValueOrDefault(99));
  Assert.AreEqual(99, TTriState<Integer>.Null.ValueOrDefault(99));
  Assert.AreEqual(7,  TTriState<Integer>.Create(7).ValueOrDefault(99));
end;

procedure TTriStateTests.NullablePropertyReflectsInnerState;
var
  O: TTriState<Integer>;
begin
  O := 5;
  Assert.IsTrue(O.Nullable.HasValue);
  Assert.AreEqual(5, O.Nullable.Value);

  O := TTriState<Integer>.Null;
  Assert.IsTrue(O.Nullable.IsNull);

  O := TTriState<Integer>.Unset;
  Assert.IsTrue(O.Nullable.IsNull, 'the inner nullable is null when Unset');
end;

procedure TTriStateTests.NamedAliasBehaves;
var
  O: TTriStateString;
begin
  Assert.IsTrue(O.IsUnset);
  O := 'hello';
  Assert.IsTrue(O.HasValue);
  Assert.AreEqual('hello', O.Value);
  O := NullValue;
  Assert.IsTrue(O.IsNull);
end;

initialization
  TDUnitX.RegisterTestFixture(TTriStateTests);

end.
