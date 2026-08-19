unit Test.radNullable.Rtti;

(*
  Coverage for the TNullableRtti bridge (radNullable.Rtti.pas) -- the
  compile-time (Variant / TValue / JSON) and runtime (RTTI-driven) layers.

  Tests map back to design invariants I-2, I-9, I-10, I-11, I-12 in
  docs/dev-note--design-invariants.md. Every returned TJSONValue is freed by the
  test (I-10 ownership); the DUnitX leak count is the assertion that this holds.
*)

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TNullableRttiTests = class
  public
    // Compile-time layer
    [Test] procedure ToVariantMapsNullAndValue;
    [Test] procedure FromVariantMapsNullAndValue;
    [Test] procedure TryFromVariantRejectsNonConvertible;
    [Test] procedure ToValueAndFromValueRoundTrip;
    [Test] procedure ToJSONEmitsNullForNull;          // I-9
    [Test] procedure ToJSONEmitsValue;
    [Test] procedure FromJSONMapsNilAndNullAndValue;
    [Test] procedure AsStringUsesNullTextAndIso;

    // I-12 : recognition by name AND shape
    [Test] procedure IsNullableRecognisesAndRejects;
    [Test] procedure GetValueTypeReturnsInnerType;

    // Runtime instance access (relies on I-2 field exposure)
    [Test] procedure InstanceHasValueAndTryGet;
    [Test] procedure SetInstanceValueExactAndCast;
    [Test] procedure SetInstanceNullClearsManaged;    // I-7 via the runtime path
    [Test] procedure MakeNullAndMakeNullableBox;

    // Scalar JSON mapping -- every supported kind
    [Test] procedure JsonRoundTripInteger;
    [Test] procedure JsonDecodeRangeChecksInteger;   // #8
    [Test] procedure JsonDecodeToleratesQuotedNumerics;  // #7
    [Test] procedure JsonDecodeKindMismatchRaisesCleanly; // #7
    [Test] procedure JsonRoundTripUInt64AboveDoublePrecision;
    [Test] procedure JsonRoundTripDateTime;
    [Test] procedure JsonRoundTripDate;
    [Test] procedure JsonRoundTripTime;
    [Test] procedure JsonRoundTripCurrency;
    [Test] procedure JsonRoundTripBoolean;
    [Test] procedure JsonRoundTripEnum;
    [Test] procedure JsonRoundTripString;
    [Test] procedure JsonRoundTripChar;
    [Test] procedure JsonRoundTripGuid;
    [Test] procedure DateTimesAreUtcToggleRoundTrips;

    // I-11 : caching returns consistent, stable field references
    [Test] procedure InspectCachesFieldReferences;
  end;

implementation

uses
  System.SysUtils,
  System.TypInfo,
  System.Rtti,
  System.Variants,
  System.JSON,
  System.DateUtils,
  radNullable,
  radNullable.Rtti;

type
  { A record with the right shape but the wrong name -- Inspect must reject it
    on the name check (I-12). }
  TLookAlikeNullable = record
    FValue: Integer;
    FHasValue: Boolean;
  end;

  TRttiColor = (rcRed, rcGreen, rcBlue);

{ TNullableRttiTests }

procedure TNullableRttiTests.ToVariantMapsNullAndValue;
var
  V: Variant;
begin
  V := TNullableRtti.ToVariant<Integer>(TNullable<Integer>.Null);
  Assert.IsTrue(VarIsNull(V), 'a null nullable must map to Variants.Null');

  V := TNullableRtti.ToVariant<Integer>(TNullable<Integer>.Create(42));
  Assert.AreEqual(42, Integer(V));
end;

procedure TNullableRttiTests.FromVariantMapsNullAndValue;
var
  N: TNullable<Integer>;
begin
  N := TNullableRtti.FromVariant<Integer>(System.Variants.Null);
  Assert.IsTrue(N.IsNull, 'Variants.Null must map to a null nullable');

  N := TNullableRtti.FromVariant<Integer>(42);
  Assert.IsTrue(N.HasValue);
  Assert.AreEqual(42, N.Value);
end;

procedure TNullableRttiTests.TryFromVariantRejectsNonConvertible;
var
  N: TNullable<Integer>;
begin
  Assert.IsFalse(TNullableRtti.TryFromVariant<Integer>('not-a-number', N),
    'a non-convertible Variant must return False');
  Assert.IsTrue(N.IsNull, 'the out nullable must be null on failure');

  Assert.WillRaise(
    procedure
    begin
      TNullableRtti.FromVariant<Integer>('not-a-number');
    end,
    ENullableConversion);
end;

procedure TNullableRttiTests.ToValueAndFromValueRoundTrip;
var
  V: TValue;
  N: TNullable<Integer>;
begin
  Assert.IsTrue(TNullableRtti.ToValue<Integer>(TNullable<Integer>.Null).IsEmpty,
    'a null nullable must produce TValue.Empty');

  V := TNullableRtti.ToValue<Integer>(TNullable<Integer>.Create(7));
  Assert.AreEqual(7, V.AsInteger);

  N := TNullableRtti.FromValue<Integer>(TValue.Empty);
  Assert.IsTrue(N.IsNull);

  N := TNullableRtti.FromValue<Integer>(TValue.From<Integer>(7));
  Assert.AreEqual(7, N.Value);
end;

procedure TNullableRttiTests.ToJSONEmitsNullForNull;
var
  J: TJSONValue;
begin
  J := TNullableRtti.ToJSON<Integer>(TNullable<Integer>.Null);
  try
    Assert.IsTrue(J is TJSONNull, 'ToJSON must emit TJSONNull for a null nullable (I-9)');
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.ToJSONEmitsValue;
var
  J: TJSONValue;
begin
  J := TNullableRtti.ToJSON<Integer>(TNullable<Integer>.Create(42));
  try
    Assert.AreEqual(Int64(42), (J as TJSONNumber).AsInt64);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.FromJSONMapsNilAndNullAndValue;
var
  LNull: TJSONNull;
  LNum: TJSONNumber;
  N: TNullable<Integer>;
begin
  Assert.IsTrue(TNullableRtti.FromJSON<Integer>(nil).IsNull, 'nil JSON maps to null');

  LNull := TJSONNull.Create;
  try
    Assert.IsTrue(TNullableRtti.FromJSON<Integer>(LNull).IsNull, 'TJSONNull maps to null');
  finally
    LNull.Free;
  end;

  LNum := TJSONNumber.Create(42);
  try
    N := TNullableRtti.FromJSON<Integer>(LNum);
    Assert.AreEqual(42, N.Value);
  finally
    LNum.Free;
  end;
end;

procedure TNullableRttiTests.AsStringUsesNullTextAndIso;
begin
  Assert.AreEqual('<null>', TNullableRtti.AsString<Integer>(TNullable<Integer>.Null, '<null>'));
  Assert.AreEqual('42', TNullableRtti.AsString<Integer>(TNullable<Integer>.Create(42)));
  Assert.AreEqual('2026-08-19',
    TNullableRtti.AsString<TDate>(TNullable<TDate>.Create(EncodeDate(2026, 8, 19))),
    'date types render as ISO 8601');
end;

procedure TNullableRttiTests.IsNullableRecognisesAndRejects;
begin
  Assert.IsTrue(TNullableRtti.IsNullable(TypeInfo(TNullable<Integer>)));
  Assert.IsFalse(TNullableRtti.IsNullable(TypeInfo(Integer)), 'a plain type is not a nullable');
  Assert.IsFalse(TNullableRtti.IsNullable(TypeInfo(TLookAlikeNullable)),
    'a same-shaped record with a different name must be rejected on the name check (I-12)');
end;

procedure TNullableRttiTests.GetValueTypeReturnsInnerType;
begin
  Assert.IsTrue(TNullableRtti.GetValueType(TypeInfo(TNullable<Integer>)) = TypeInfo(Integer));
  Assert.IsTrue(TNullableRtti.GetValueType(TypeInfo(Integer)) = nil);
end;

procedure TNullableRttiTests.InstanceHasValueAndTryGet;
var
  N: TNullable<Integer>;
  V: TValue;
begin
  N := TNullable<Integer>.Create(5);
  Assert.IsTrue(TNullableRtti.InstanceHasValue(TypeInfo(TNullable<Integer>), @N));
  Assert.IsTrue(TNullableRtti.TryGetInstanceValue(TypeInfo(TNullable<Integer>), @N, V));
  Assert.AreEqual(5, V.AsInteger);

  N.Clear;
  Assert.IsFalse(TNullableRtti.InstanceHasValue(TypeInfo(TNullable<Integer>), @N));
  Assert.IsFalse(TNullableRtti.TryGetInstanceValue(TypeInfo(TNullable<Integer>), @N, V));
end;

procedure TNullableRttiTests.SetInstanceValueExactAndCast;
var
  N: TNullable<Integer>;
begin
  TNullableRtti.SetInstanceValue(TypeInfo(TNullable<Integer>), @N, TValue.From<Integer>(9));
  Assert.AreEqual(9, N.Value);

  { A wider Int64 (e.g. straight from a JSON parser) must cast into a
    TNullable<Integer>. }
  TNullableRtti.SetInstanceValue(TypeInfo(TNullable<Integer>), @N, TValue.From<Int64>(123));
  Assert.AreEqual(123, N.Value);
end;

procedure TNullableRttiTests.SetInstanceNullClearsManaged;
var
  S: TNullable<string>;
begin
  S := TNullable<string>.Create('hello');
  TNullableRtti.SetInstanceNull(TypeInfo(TNullable<string>), @S);
  Assert.IsTrue(S.IsNull);
  Assert.AreEqual('', S.ValueOrDefault, 'SetInstanceNull must clear the stored value, not just the flag');
end;

procedure TNullableRttiTests.MakeNullAndMakeNullableBox;
var
  V: TValue;
  Inner: TValue;
begin
  V := TNullableRtti.MakeNull(TypeInfo(TNullable<Integer>));
  Assert.IsFalse(TNullableRtti.InstanceHasValue(TypeInfo(TNullable<Integer>), V.GetReferenceToRawData));

  V := TNullableRtti.MakeNullable(TypeInfo(TNullable<Integer>), TValue.From<Integer>(7));
  Assert.IsTrue(TNullableRtti.InstanceHasValue(TypeInfo(TNullable<Integer>), V.GetReferenceToRawData));
  Assert.IsTrue(TNullableRtti.TryGetInstanceValue(TypeInfo(TNullable<Integer>), V.GetReferenceToRawData, Inner));
  Assert.AreEqual(7, Inner.AsInteger);
end;

procedure TNullableRttiTests.JsonRoundTripInteger;
var
  J: TJSONValue;
begin
  J := TNullableRtti.ValueToJSON(TypeInfo(Integer), TValue.From<Integer>(42));
  try
    Assert.AreEqual(Int64(42), (J as TJSONNumber).AsInt64);
    Assert.AreEqual(42, TNullableRtti.JSONToValue(TypeInfo(Integer), J).AsInteger);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonDecodeRangeChecksInteger;
var
  LNum: TJSONNumber;
begin
  // Out of range for a sub-Integer ordinal -> raises instead of truncating.
  LNum := TJSONNumber.Create(40000); // > High(SmallInt) = 32767
  try
    Assert.WillRaise(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(SmallInt), LNum);
      end,
      ENullableConversion, 'out-of-range SmallInt must raise, not truncate');
  finally
    LNum.Free;
  end;

  LNum := TJSONNumber.Create(300); // > High(Byte) = 255
  try
    Assert.WillRaise(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Byte), LNum);
      end,
      ENullableConversion);
  finally
    LNum.Free;
  end;

  // In-range values for the sub-Integer subtypes still decode.
  LNum := TJSONNumber.Create(200);
  try
    Assert.AreEqual(200, TNullableRtti.JSONToValue(TypeInfo(Byte), LNum).AsInteger);
  finally
    LNum.Free;
  end;

  LNum := TJSONNumber.Create(30000);
  try
    Assert.AreEqual(30000, TNullableRtti.JSONToValue(TypeInfo(SmallInt), LNum).AsInteger);
  finally
    LNum.Free;
  end;

  // Integer full range is unaffected.
  LNum := TJSONNumber.Create(Int64(High(Integer)));
  try
    Assert.AreEqual(High(Integer), TNullableRtti.JSONToValue(TypeInfo(Integer), LNum).AsInteger);
  finally
    LNum.Free;
  end;

  // Cardinal value above High(Integer) must decode (otULong bounds handled, not
  // read as -1 from the signed MaxValue field).
  LNum := TJSONNumber.Create(Int64(3000000000)); // > High(Integer), < High(Cardinal)
  try
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(Cardinal), LNum).AsOrdinal = 3000000000);
  finally
    LNum.Free;
  end;
end;

procedure TNullableRttiTests.JsonDecodeToleratesQuotedNumerics;
var
  LStr: TJSONString;
begin
  // Quoted integer -> Integer.
  LStr := TJSONString.Create('42');
  try
    Assert.AreEqual(42, TNullableRtti.JSONToValue(TypeInfo(Integer), LStr).AsInteger);
  finally
    LStr.Free;
  end;

  // Quoted large long -> Int64.
  LStr := TJSONString.Create('9223372036854775807');
  try
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(Int64), LStr).AsInt64 = High(Int64));
  finally
    LStr.Free;
  end;

  // Quoted UInt64 above 2^63 (the real AWS "quoted large long" case).
  LStr := TJSONString.Create('18446744073709551615');
  try
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(UInt64), LStr).AsUInt64 = High(UInt64));
  finally
    LStr.Free;
  end;

  // Quoted Currency, exact.
  LStr := TJSONString.Create('123456789012345.6789');
  try
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(Currency), LStr).AsCurrency =
      StrToCurr('123456789012345.6789', TFormatSettings.Invariant));
  finally
    LStr.Free;
  end;

  // Quoted Double.
  LStr := TJSONString.Create('1.5');
  try
    Assert.AreEqual(Extended(1.5), Extended(TNullableRtti.JSONToValue(TypeInfo(Double), LStr).AsExtended), 1E-9);
  finally
    LStr.Free;
  end;

  // A quoted out-of-range value still range-checks (composes with #8).
  LStr := TJSONString.Create('40000');
  try
    Assert.WillRaise(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(SmallInt), LStr);
      end,
      ENullableConversion);
  finally
    LStr.Free;
  end;
end;

procedure TNullableRttiTests.JsonDecodeKindMismatchRaisesCleanly;
var
  LBool: TJSONBool;
  LArr: TJSONArray;
begin
  // A JSON bool into a numeric field must raise the unit's own exception, not a
  // raw EInvalidCast from an "as TJSONNumber" hard cast.
  LBool := TJSONBool.Create(True);
  try
    Assert.WillRaise(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Integer), LBool);
      end,
      ENullableConversion, 'JSON bool into a numeric field must raise ENullableConversion');
  finally
    LBool.Free;
  end;

  LArr := TJSONArray.Create;
  try
    Assert.WillRaise(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Double), LArr);
      end,
      ENullableConversion);
  finally
    LArr.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripUInt64AboveDoublePrecision;
var
  J: TJSONValue;
  LU: UInt64;
begin
  LU := High(UInt64); // 18446744073709551615 -- exceeds Int64 and Double precision
  J := TNullableRtti.ValueToJSON(TypeInfo(UInt64), TValue.From<UInt64>(LU));
  try
    Assert.AreEqual('18446744073709551615', (J as TJSONNumber).Value,
      'UInt64 must serialise via decimal text, not a lossy Double');
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(UInt64), J).AsUInt64 = LU);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripDateTime;
var
  J: TJSONValue;
  LDT: TDateTime;
begin
  LDT := EncodeDateTime(2026, 8, 19, 13, 45, 30, 0);
  J := TNullableRtti.ValueToJSON(TypeInfo(TDateTime), TValue.From<TDateTime>(LDT));
  try
    Assert.IsTrue((J as TJSONString).Value.StartsWith('2026-08-19T13:45:30'), 'ISO 8601 date-time');
    Assert.AreEqual(Extended(LDT), Extended(TNullableRtti.JSONToValue(TypeInfo(TDateTime), J).AsType<TDateTime>), 1E-5);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripDate;
var
  J: TJSONValue;
  LDate: TDate;
begin
  LDate := EncodeDate(2026, 8, 19);
  J := TNullableRtti.ValueToJSON(TypeInfo(TDate), TValue.From<TDate>(LDate));
  try
    Assert.AreEqual('2026-08-19', (J as TJSONString).Value);
    Assert.AreEqual(Extended(LDate), Extended(TNullableRtti.JSONToValue(TypeInfo(TDate), J).AsType<TDate>), 1E-5);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripTime;
var
  J: TJSONValue;
  LTime: TTime;
begin
  LTime := EncodeTime(13, 45, 30, 0);
  J := TNullableRtti.ValueToJSON(TypeInfo(TTime), TValue.From<TTime>(LTime));
  try
    Assert.AreEqual('13:45:30.000', (J as TJSONString).Value);
    Assert.AreEqual(Extended(LTime), Extended(TNullableRtti.JSONToValue(TypeInfo(TTime), J).AsType<TTime>), 1E-5);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripCurrency;
var
  J: TJSONValue;
  LCur: Currency;
begin
  { A large 4-decimal value with more significant digits than Double can hold,
    built from text so no precision is lost at the literal stage. The old
    AsCurrency->Double->AsCurrency path corrupted this; CurrToStr/StrToCurr keeps
    it exact. Currency '=' is an exact fixed-point comparison. }
  LCur := StrToCurr('123456789012345.6789', TFormatSettings.Invariant);
  J := TNullableRtti.ValueToJSON(TypeInfo(Currency), TValue.From<Currency>(LCur));
  try
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(Currency), J).AsCurrency = LCur,
      'exact 4-decimal Currency must survive the JSON round-trip');
  finally
    J.Free;
  end;

  // A small value still round-trips.
  LCur := 12345.6789;
  J := TNullableRtti.ValueToJSON(TypeInfo(Currency), TValue.From<Currency>(LCur));
  try
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(Currency), J).AsCurrency = LCur);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripBoolean;
var
  J: TJSONValue;
begin
  J := TNullableRtti.ValueToJSON(TypeInfo(Boolean), TValue.From<Boolean>(True));
  try
    Assert.IsTrue(J is TJSONBool, 'Boolean must map to a JSON bool, not a string');
    Assert.IsTrue((J as TJSONBool).AsBoolean);
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(Boolean), J).AsBoolean);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripEnum;
var
  J: TJSONValue;
begin
  J := TNullableRtti.ValueToJSON(TypeInfo(TRttiColor), TValue.From<TRttiColor>(rcGreen));
  try
    Assert.AreEqual('rcGreen', (J as TJSONString).Value, 'enums serialise by member name');
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(TRttiColor), J).AsType<TRttiColor> = rcGreen);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripString;
var
  J: TJSONValue;
begin
  J := TNullableRtti.ValueToJSON(TypeInfo(string), TValue.From<string>('hi'));
  try
    Assert.AreEqual('hi', (J as TJSONString).Value);
    Assert.AreEqual('hi', TNullableRtti.JSONToValue(TypeInfo(string), J).AsString);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripChar;
var
  J: TJSONValue;
begin
  J := TNullableRtti.ValueToJSON(TypeInfo(Char), TValue.From<Char>('X'));
  try
    Assert.AreEqual('X', (J as TJSONString).Value);
    Assert.AreEqual('X', string(TNullableRtti.JSONToValue(TypeInfo(Char), J).AsType<Char>));
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripGuid;
var
  J: TJSONValue;
  LGuid: TGUID;
begin
  LGuid := StringToGUID('{12345678-1234-1234-1234-1234567890AB}');
  J := TNullableRtti.ValueToJSON(TypeInfo(TGUID), TValue.From<TGUID>(LGuid));
  try
    Assert.IsTrue(IsEqualGUID(TNullableRtti.JSONToValue(TypeInfo(TGUID), J).AsType<TGUID>, LGuid));
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.DateTimesAreUtcToggleRoundTrips;
var
  J: TJSONValue;
  LDT, LBack: TDateTime;
  LSaved: Boolean;
begin
  LDT := EncodeDateTime(2026, 8, 19, 13, 45, 30, 0);
  LSaved := TNullableRtti.DateTimesAreUTC;
  Assert.IsTrue(LSaved, 'DateTimesAreUTC defaults to True');
  try
    { Both flag states must round-trip the instant. With UTC=False the text is
      shifted by the local bias on the way out and back on the way in, so the
      value is preserved regardless of the machine's time zone. }
    TNullableRtti.DateTimesAreUTC := True;
    J := TNullableRtti.ValueToJSON(TypeInfo(TDateTime), TValue.From<TDateTime>(LDT));
    try
      Assert.IsTrue((J as TJSONString).Value.EndsWith('Z'), 'UTC encoding is Z-suffixed');
      LBack := TNullableRtti.JSONToValue(TypeInfo(TDateTime), J).AsType<TDateTime>;
    finally
      J.Free;
    end;
    Assert.AreEqual(Extended(LDT), Extended(LBack), 1E-5);

    TNullableRtti.DateTimesAreUTC := False;
    J := TNullableRtti.ValueToJSON(TypeInfo(TDateTime), TValue.From<TDateTime>(LDT));
    try
      LBack := TNullableRtti.JSONToValue(TypeInfo(TDateTime), J).AsType<TDateTime>;
    finally
      J.Free;
    end;
    Assert.AreEqual(Extended(LDT), Extended(LBack), 1E-5);
  finally
    TNullableRtti.DateTimesAreUTC := LSaved;
  end;
end;

procedure TNullableRttiTests.InspectCachesFieldReferences;
var
  LInfo1, LInfo2: TNullableTypeInfo;
begin
  LInfo1 := TNullableRtti.Inspect(TypeInfo(TNullable<Integer>));
  LInfo2 := TNullableRtti.Inspect(TypeInfo(TNullable<Integer>));

  Assert.IsTrue(LInfo1.IsNullable and LInfo2.IsNullable);
  Assert.IsTrue(LInfo1.ValueType = LInfo2.ValueType);
  { Same cached TRttiField instance across calls -- the context is kept open so
    these stay valid (I-11). }
  Assert.IsTrue(LInfo1.ValueField = LInfo2.ValueField);
  Assert.IsTrue(LInfo1.HasValueField = LInfo2.HasValueField);
end;

initialization
  TDUnitX.RegisterTestFixture(TNullableRttiTests);

end.
