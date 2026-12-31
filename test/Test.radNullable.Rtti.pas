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
    [Test] procedure JsonDecodesLiteralWireNumbers;   // #25
    [Test] procedure JsonRoundTripSignedInt64AndDouble;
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

    { #47. DateTimesAreUTC=False converts through TTimeZone.Local, so its round trip is
      only total where every wall-clock time exists and is unique. The transitions are
      discovered from the RUNNING zone rather than hardcoded, because deriving them from
      the machine's own rules is the defect this pins, not the fix. }
    [Test] procedure DateTimeEncodingAtDstTransitions;

    // I-11 : caching returns consistent, stable field references
    [Test] procedure InspectCachesFieldReferences;

    { Error contract (#7). Every documented failure path must raise
      ENullableConversion -- never a raw EInvalidCast -- and must name the target
      type (and, on a kind mismatch, the JSON kind) in the message. The message
      content is asserted, not just the exception class: the named type/kind is
      the part #7 actually specified, so a class-only assertion would let a
      message regression through. }
    [Test] procedure ValueToJSONRejectsUnmappedTypes;
    [Test] procedure JSONToValueRejectsNullAndMissingTypeInfo;
    [Test] procedure JSONToValueRejectsMalformedNumerics;
    [Test] procedure JSONToValueRejectsBadEnumAndEmptyChar;
    [Test] procedure JSONToValueRejectsUnmappedTypes;
    [Test] procedure JSONToValueNamesTargetTypeAndJsonKind;
    [Test] procedure RuntimeHelpersRejectNonNullableTypes;
    [Test] procedure SetInstanceValueRejectsUncastableValue;
    [Test] procedure SetInstanceValueMapsEmptyValueToNull;   // #17

    { I-14 completion (#19). The #7 work only covered the NUMERIC branches, so a
      wrong JSON kind against a date / time / boolean / enum / GUID target still
      leaked EInvalidCast, and malformed-but-right-kind text leaked EConvertError
      from the raising RTL converters. }
    [Test] procedure JSONToValueRejectsWrongKindForQuotedTargets;
    [Test] procedure JSONToValueRejectsMalformedDateTimeAndGuidText;
    [Test] procedure CompileTimeLayerWrapsTypeMismatches;

    { #29. The string and char branches read AJSON.Value directly to keep the
      tolerated number-as-token-text coercion, but TJSONValue.Value is an empty
      string for a container -- so an object or an array was accepted and written
      as a present empty value instead of being rejected. }
    [Test] procedure JSONToValueRejectsContainersForScalarTargets;
    [Test] procedure RejectedDecodePreservesExistingValue;

    { #31. IsBooleanType accepts ByteBool / WordBool / LongBool as well as Boolean, and
      those three represent True as all-bits-set rather than 1. The decoder stored
      Ord(True), so a round-tripped value tested as true but compared unequal to the
      original. }
    [Test] procedure JsonRoundTripExtendedBooleans;
    [Test] procedure DecodedBooleanUsesTheTypesOwnTrue;

    { #30. RFC 8259 has no NaN or infinity literal, so the encoder must refuse one rather
      than emit the bare NAN / INF tokens it used to; an out-of-range float must be
      rejected on decode rather than leaking EOverflow (10.4/11) or silently becoming
      infinity (12/13); and a Double must survive the round trip exactly. }
    { #28. TValue.FromVariant raises for a Variant it cannot box at all, BEFORE TryAsType
      is reached, so a variant array made the Try function itself raise; and ToVariant
      leaked EInvalidCast for a T no Variant type represents. }
    [Test] procedure VariantConversionsHonourTheErrorContract;
    [Test] procedure VariantRoundTripsEveryConvertibleAlias;

    { #26. TValue.TryCast / TryAsType report a NARROWING ordinal cast as a success while
      storing the low bytes, so every conversion path could leave a nullable claiming
      HasValue for a value the caller never supplied -- with no exception to catch. The
      JSON decode had a guard from #8, but it derived its limits from the storage width,
      so a declared subrange was checked against the wrong range entirely. }
    [Test] procedure NarrowingConversionsAreRejected;
    [Test] procedure DeclaredSubrangesUseTheirDeclaredBounds;
    [Test] procedure OrdinalRangeEndsAndOverflowsAreChecked;
    [Test] procedure RejectedNarrowingPreservesDestination;

    { #44. The ENCODE side of the same family. ValueToJSON read a tkInteger through
      AsInt64, which special-cases Cardinal by exact type identity and sign-extends every
      other Cardinal-width tkInteger type -- so a declared 0..3000000000 holding its
      maximum was written out as -1294967296, and #26 had just taught the decoder to
      accept exactly those values. }
    [Test] procedure IntegerSubrangesEncodeTheirDeclaredValue;

    { #27. On 10.4, 11 and 12 TJSONNumber DESCENDS FROM TJSONString, so StringText's
      "is TJSONString" gate was True for a number and every quoted-value branch accepted
      one. Not merely a wrong exception message: an unquoted 13 decoded into a TTime as
      13:00:00 on those three versions. }
    [Test] procedure UnquotedNumberIsRefusedByQuotedTargets;

    { #32. I-15's guards tested TValue.IsEmpty, which is True for a nil dynamic array, a
      nil object and a nil interface -- all PRESENT values -- so a present empty TBytes
      came back null from its own ToValue / FromValue round trip, and on the tri-state
      path became an explicit null. The discriminator is now TypeInfo = nil, so only the
      untyped TValue.Empty means null. }
    [Test] procedure TypedEmptyValuesStayPresent;
    [Test] procedure TypedEmptyCannotSatisfyAnUnrelatedTarget;

    [Test] procedure JsonRejectsNonFiniteFloatsOnEncode;
    [Test] procedure JsonFloatDecodeRangeChecksAndRejectsNonFinite;
    [Test] procedure JsonDoubleEmitsExactText;
  end;

implementation

uses
  System.SysUtils,
  System.TypInfo,
  System.Math,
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

  { Declared subranges, for the #26 bounds work. Each one's STORAGE is wider than its
    DECLARATION -- 1..12 lives in an unsigned byte, 200..300 in a word -- and that gap is
    what #8's OrdType-derived limits could not see. TRttiBigCardinal and TRttiBigInt64 are
    here because their declared maxima sit above High(Integer) and High(Int32)
    respectively, which is where a signed reading of the type data goes wrong. }
  TRttiMonth = 1 .. 12;
  TRttiSignedSmall = -5 .. 5;
  TRttiMidRange = 200 .. 300;
  TRttiBigCardinal = 0 .. 3000000000;
  TRttiBigInt64 = 0 .. 10000000000;

  { A kind the scalar mapper deliberately does not handle (tkSet), used to reach
    the "No JSON mapping for %s" fallthrough in both directions. }
  TRttiColors = set of TRttiColor;

  { Declared locally rather than using System.SysUtils.TBytes, so the #32 assertions name a
    type this unit owns and a future RTL change to that alias cannot quietly move them. }
  TRttiBytes = array of Byte;

  { A nested routine may not take type parameters (E2531), and a DUnitX test method cannot
    itself be generic -- so the per-type Variant round trip lives here, the same shape
    Test.radNullable.Aliases uses for its contract walks. }
  TVariantTrip<T> = class
  public
    class procedure Run(const AName: string; const ASample: T); static;
  end;

{ Captures the message of an expected ENullableConversion.

  Assert.WillRaise only proves the exception CLASS, and DUnitX's
  WillRaiseWithMessage compares the whole message exactly, which would bind these
  tests to punctuation. The error contract is about the message naming the target
  type and JSON kind, so capture the text and assert on substrings. A different
  exception class fails loudly with its own class and message, which is what makes
  an EInvalidCast regression visible rather than silently "an exception". }
function CaptureConversionError(const AProc: TProc): string;
begin
  try
    AProc();
  except
    on E: Exception do
    begin
      Assert.IsTrue(E is ENullableConversion,
        'expected ENullableConversion but got ' + E.ClassName + ': ' + E.Message);
      Exit(E.Message);
    end;
  end;
  Assert.Fail('expected ENullableConversion but no exception was raised');
  Result := '';
end;

{ Encodes a value and returns its JSON text, freeing the node. Keeps the ownership
  discipline (I-10) out of the assertions, which otherwise need a try/finally each. }
function CaptureJson(ATypeInfo: PTypeInfo; const AValue: TValue): string;
var
  LJson: TJSONValue;
begin
  LJson := TNullableRtti.ValueToJSON(ATypeInfo, AValue);
  try
    Result := LJson.ToJSON;
  finally
    LJson.Free;
  end;
end;

{ TVariantTrip<T> }

class procedure TVariantTrip<T>.Run(const AName: string; const ASample: T);
var
  LBack: TNullable<T>;
begin
  LBack := TNullableRtti.FromVariant<T>(TNullableRtti.ToVariant<T>(TNullable<T>.Create(ASample)));
  Assert.IsTrue(LBack.HasValue, AName + ': the round trip must produce a value');
  Assert.IsTrue(LBack.Equals(ASample), AName + ': the round trip must preserve the value');
end;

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

  // Every OrdType arm of the bounds table must be exercised, or an arm could
  // carry the wrong limits unnoticed: otSByte and otUWord round out the set
  // alongside the Byte / SmallInt / Integer / Cardinal cases below.
  LNum := TJSONNumber.Create(-100);
  try
    Assert.AreEqual(-100, TNullableRtti.JSONToValue(TypeInfo(ShortInt), LNum).AsInteger);
  finally
    LNum.Free;
  end;

  LNum := TJSONNumber.Create(200);
  try
    Assert.WillRaise(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(ShortInt), LNum);
      end,
      ENullableConversion, 'out-of-range ShortInt must raise, not truncate');
  finally
    LNum.Free;
  end;

  LNum := TJSONNumber.Create(60000);
  try
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(Word), LNum).AsOrdinal = 60000);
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
    { Asserted through ToJSON, not Value. On 10.4 Sydney the Value accessor renders the
      number rather than returning the token and cannot represent a UInt64 above
      High(Int64) at all, so this assertion used to fail on the SERIALISED form and
      report it as a decode defect -- the encode half was correct throughout (#25). }
    Assert.AreEqual('18446744073709551615', (J as TJSONNumber).ToJSON,
      'UInt64 must serialise via decimal text, not a lossy Double');
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(UInt64), J).AsUInt64 = LU);
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.JsonDecodesLiteralWireNumbers;
var
  LRoot: TJSONValue;
  LObj: TJSONObject;
begin
  { Wire input this unit did not produce. Every other numeric check in this fixture
    encodes with ValueToJSON and then decodes the node it got back, so an encoder and a
    decoder agreeing on a WRONG format would leave both passing. #25 was that hazard from
    the other side -- the serialised token was correct the whole time and only the decode
    was broken -- so parsing a literal payload, with this unit's encoder out of the loop
    entirely, is what makes the guarantee a wire-format one rather than a self-consistency
    one.

    The two values are the ones #25 actually corrupted: a 4-decimal Currency with more
    significant digits than a Double can hold, and a UInt64 above High(Int64). }
  LRoot := TJSONObject.ParseJSONValue('{"amount":123456789012345.6789,"ticks":18446744073709551615}');
  Assert.IsNotNull(LRoot, 'the literal payload must parse');
  try
    LObj := LRoot as TJSONObject;
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(Currency), LObj.Values['amount']).AsCurrency =
      StrToCurr('123456789012345.6789', TFormatSettings.Invariant),
      'an exact 4-decimal Currency must decode from a literal JSON number');
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(UInt64), LObj.Values['ticks']).AsUInt64 = High(UInt64),
      'High(UInt64) must decode from a literal JSON number');
  finally
    LRoot.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripSignedInt64AndDouble;
var
  J: TJSONValue;
begin
  { The UInt64 test above only drives the unsigned tkInt64 branch, and the Double
    cases elsewhere only drive the DECODE side. These two cover the remaining
    ValueToJSON arms: signed tkInt64, and the tkFloat fallthrough for a plain
    float type (everything that is not TDateTime / TDate / TTime / Currency). }
  J := TNullableRtti.ValueToJSON(TypeInfo(Int64), TValue.From<Int64>(Low(Int64)));
  try
    Assert.AreEqual('-9223372036854775808', (J as TJSONNumber).Value);
    Assert.IsTrue(TNullableRtti.JSONToValue(TypeInfo(Int64), J).AsInt64 = Low(Int64));
  finally
    J.Free;
  end;

  J := TNullableRtti.ValueToJSON(TypeInfo(Double), TValue.From<Double>(1.5));
  try
    Assert.AreEqual(Extended(1.5), Extended((J as TJSONNumber).AsDouble), 1E-9);
    Assert.AreEqual(Extended(1.5), Extended(TNullableRtti.JSONToValue(TypeInfo(Double), J).AsExtended), 1E-9);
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
  { The ENCODE half, pinned on its own rather than only through the round trip. #25 was
    purely a decode defect -- the serialised token was correct on every version the whole
    time -- and an assertion on the emitted text is what stops an encoder and a decoder
    from later agreeing on a wrong format and both passing. }
  Assert.AreEqual('123456789012345.6789', CaptureJson(TypeInfo(Currency), TValue.From<Currency>(LCur)),
    'Currency must serialise as its exact 4-decimal text');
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
    { Both flag states must round-trip this instant. Note what UTC=False actually does,
      because the comment here used to describe it wrongly: DateToISO8601 does NOT shift
      the digits: it writes the local wall clock verbatim and appends the zone's offset
      (so '...T13:45:30.000-05:00'), and the decoder converts that back. The round trip
      therefore holds for any instant whose wall-clock time exists and is unique in the
      running zone -- which is a property of THIS instant, an ordinary August afternoon,
      not a general guarantee. DateTimeEncodingAtDstTransitions covers the instants where
      it does not hold. }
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

{ #47. Discovers the running zone's own transitions by scanning a year and asking
  TTimeZone for each slot's TLocalTimeType, rather than hardcoding a rule. Hardcoding US
  dates would make the test pass in one zone and be vacuous everywhere else, and deriving
  the EXPECTED VALUES from the machine's rules is the very mistake this pins -- so the
  zone supplies only the INSTANTS, never the expected outcome. }
function FindLocalTimeType(AYear: Word; AWanted: TLocalTimeType; out AFound: TDateTime): Boolean;
var
  LDT, LEnd: TDateTime;
  LType: TLocalTimeType;
begin
  AFound := 0;
  LDT := EncodeDate(AYear, 1, 1);
  LEnd := EncodeDate(AYear, 12, 31) + 1;
  while LDT < LEnd do
  begin
    { GetLocalTimeType is total -- unlike GetUTCOffset it does not raise on an invalid
      time, which is the whole reason it can be used to FIND one. }
    LType := TTimeZone.Local.GetLocalTimeType(LDT);
    if LType = AWanted then
    begin
      AFound := LDT;
      Exit(True);
    end;
    LDT := IncMinute(LDT, 15);
  end;
  Result := False;
end;

procedure TNullableRttiTests.DateTimeEncodingAtDstTransitions;
const
  CProbeYear = 2026;
var
  LGap, LAmbiguous, LBack: TDateTime;
  LHasGap, LHasAmbiguous: Boolean;
  LSaved: Boolean;
  LMsg: string;

  function RoundTrip(const ADT: TDateTime): TDateTime;
  var
    J: TJSONValue;
  begin
    J := TNullableRtti.ValueToJSON(TypeInfo(TDateTime), TValue.From<TDateTime>(ADT));
    try
      Result := TNullableRtti.JSONToValue(TypeInfo(TDateTime), J).AsType<TDateTime>;
    finally
      J.Free;
    end;
  end;

begin
  LSaved := TNullableRtti.DateTimesAreUTC;
  try
    LHasGap := FindLocalTimeType(CProbeYear, lttInvalid, LGap);
    LHasAmbiguous := FindLocalTimeType(CProbeYear, lttAmbiguous, LAmbiguous);

    { UTC=True involves no time zone at all, so it is exact at EVERY instant including
      these two. Asserted first and unconditionally: it is the half of the contract that
      holds everywhere, and it must keep holding precisely at the instants where the
      other half does not. }
    TNullableRtti.DateTimesAreUTC := True;
    if LHasGap then
      Assert.AreEqual(Extended(LGap), Extended(RoundTrip(LGap)), 1E-9,
        'UTC=True must round-trip a gap wall-clock time exactly -- no zone is consulted');
    if LHasAmbiguous then
      Assert.AreEqual(Extended(LAmbiguous), Extended(RoundTrip(LAmbiguous)), 1E-9,
        'UTC=True must round-trip an ambiguous wall-clock time exactly');

    TNullableRtti.DateTimesAreUTC := False;

    { The AMBIGUOUS fall-back hour round-trips EXACTLY, which is worth stating plainly
      because the opposite is the intuitive guess. DateToISO8601 emits the wall clock plus
      an explicit offset, and that offset disambiguates which of the two occurrences was
      meant -- the standard-time one, since GetUTCOffset is called without ForceDaylight.
      The decoder then maps it back to the same wall clock. Measured identical on 10.4,
      11, 12 and 13, both platforms. }
    if LHasAmbiguous then
    begin
      LBack := RoundTrip(LAmbiguous);
      Assert.AreEqual(Extended(LAmbiguous), Extended(LBack), 1E-9,
        'UTC=False must round-trip the ambiguous fall-back hour exactly; the emitted offset names which occurrence was meant');
    end;

    { The GAP is the one instant UTC=False cannot encode: the wall clock does not exist
      locally, so TTimeZone.GetUTCOffset raises. The contract is that it surfaces as
      ENullableConversion (I-14) rather than the RTL's ELocalTimeInvalid, and that the
      message says which type and why. Asserting the CLASS alone would pass even if the
      arm were removed and a bare ELocalTimeInvalid leaked, since that descends from
      Exception too -- so the class is pinned exactly, not by ancestry. }
    if LHasGap then
    begin
      Assert.WillRaise(
        procedure
        begin
          TNullableRtti.ValueToJSON(TypeInfo(TDateTime), TValue.From<TDateTime>(LGap));
        end,
        ENullableConversion,
        'encoding a daylight-saving gap time with UTC=False must raise the contract class, not ELocalTimeInvalid');

      LMsg := '';
      try
        TNullableRtti.ValueToJSON(TypeInfo(TDateTime), TValue.From<TDateTime>(LGap));
      except
        on E: ENullableConversion do
          LMsg := E.Message;
      end;
      Assert.IsTrue(LMsg.Contains('TDateTime'), 'the message must name the target type; got: ' + LMsg);
      Assert.IsTrue(LMsg.Contains('does not exist'), 'the message must say why; got: ' + LMsg);
      Assert.IsTrue(LMsg.Contains(TTimeZone.Local.ID), 'the message must name the zone; got: ' + LMsg);
      Assert.IsTrue(LMsg.Contains('DateTimesAreUTC'), 'the message must point at the way out; got: ' + LMsg);
    end;

    { A zone with no transitions leaves both halves above unexercised. Report that as a
      stated reason rather than letting the test go green having asserted nothing about
      the thing it is named for. DUnitX exposes no runtime "skip", so this is a pass
      carrying the explanation -- which still beats a silent tick, and it must come last
      because Assert.Pass raises to exit. }
    if not (LHasGap or LHasAmbiguous) then
      Assert.Pass(Format('SKIPPED: time zone "%s" has no DST transition in %d, so the gap ' +
        'and ambiguous-hour contracts could not be exercised. The UTC=True half is ' +
        'unaffected and is covered by DateTimesAreUtcToggleRoundTrips.',
        [TTimeZone.Local.ID, CProbeYear]));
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

procedure TNullableRttiTests.ValueToJSONRejectsUnmappedTypes;
var
  LMsg: string;
  LLookAlike: TLookAlikeNullable;
begin
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.ValueToJSON(nil, TValue.From<Integer>(1)).Free;
    end);
  Assert.IsTrue(LMsg.Contains('no type information'), 'got: ' + LMsg);

  LLookAlike := Default(TLookAlikeNullable);
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.ValueToJSON(TypeInfo(TLookAlikeNullable),
        TValue.From<TLookAlikeNullable>(LLookAlike)).Free;
    end);
  Assert.IsTrue(LMsg.Contains('TLookAlikeNullable'),
    'an unmapped record must be named in the message; got: ' + LMsg);

  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.ValueToJSON(TypeInfo(TRttiColors),
        TValue.From<TRttiColors>([rcRed])).Free;
    end);
  Assert.IsTrue(LMsg.Contains('TRttiColors'),
    'an unmapped kind must be named in the message; got: ' + LMsg);
end;

procedure TNullableRttiTests.JSONToValueRejectsNullAndMissingTypeInfo;
var
  LMsg: string;
  LNum: TJSONNumber;
  LNull: TJSONNull;
begin
  LNum := TJSONNumber.Create(1);
  try
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(nil, LNum);
      end);
    Assert.IsTrue(LMsg.Contains('no type information'), 'got: ' + LMsg);
  finally
    LNum.Free;
  end;

  { nil and TJSONNull are the caller's cue to test for null first -- the decoder
    must say so rather than producing a default value. }
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.JSONToValue(TypeInfo(Integer), nil);
    end);
  Assert.IsTrue(LMsg.Contains('test for null first'), 'got: ' + LMsg);

  LNull := TJSONNull.Create;
  try
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Integer), LNull);
      end);
    Assert.IsTrue(LMsg.Contains('test for null first'), 'got: ' + LMsg);
  finally
    LNull.Free;
  end;
end;

procedure TNullableRttiTests.JSONToValueRejectsMalformedNumerics;
var
  LStr: TJSONString;

  function MsgFor(ATypeInfo: PTypeInfo): string;
  begin
    Result := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(ATypeInfo, LStr);
      end);
  end;

begin
  { Quoted numerics are accepted (#7), so the text still has to parse. Each
    numeric branch has its own parse guard and its own message. }
  LStr := TJSONString.Create('not-a-number');
  try
    Assert.IsTrue(MsgFor(TypeInfo(Integer)).Contains('Integer'), 'tkInteger parse failure must name the target type');
    Assert.IsTrue(MsgFor(TypeInfo(Int64)).Contains('Int64'), 'Int64 parse failure must name the target type');
    Assert.IsTrue(MsgFor(TypeInfo(UInt64)).Contains('UInt64'), 'UInt64 parse failure must name the target type');
    Assert.IsTrue(MsgFor(TypeInfo(Currency)).Contains('Currency'), 'Currency parse failure must name the target type');
    Assert.IsTrue(MsgFor(TypeInfo(Double)).Contains('Double'), 'Double parse failure must name the target type');
  finally
    LStr.Free;
  end;
end;

procedure TNullableRttiTests.JSONToValueRejectsBadEnumAndEmptyChar;
var
  LMsg: string;
  LStr: TJSONString;
begin
  LStr := TJSONString.Create('rcPurple');
  try
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(TRttiColor), LStr);
      end);
    Assert.IsTrue(LMsg.Contains('rcPurple') and LMsg.Contains('TRttiColor'),
      'an unknown enum member must name both the value and the enum; got: ' + LMsg);
  finally
    LStr.Free;
  end;

  LStr := TJSONString.Create('');
  try
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Char), LStr);
      end);
    Assert.IsTrue(LMsg.Contains('empty'),
      'an empty string cannot yield a character; got: ' + LMsg);
  finally
    LStr.Free;
  end;
end;

procedure TNullableRttiTests.JSONToValueRejectsUnmappedTypes;
var
  LMsg: string;
  LStr: TJSONString;
begin
  LStr := TJSONString.Create('anything');
  try
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(TLookAlikeNullable), LStr);
      end);
    Assert.IsTrue(LMsg.Contains('TLookAlikeNullable'), 'got: ' + LMsg);

    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(TRttiColors), LStr);
      end);
    Assert.IsTrue(LMsg.Contains('TRttiColors'), 'got: ' + LMsg);
  finally
    LStr.Free;
  end;
end;

procedure TNullableRttiTests.JSONToValueNamesTargetTypeAndJsonKind;
var
  LMsg: string;
  LBool: TJSONBool;
begin
  { The NumericText guard is the one #7 was filed for: a hard "as TJSONNumber"
    cast here used to leak EInvalidCast. The message must identify BOTH the JSON
    kind that arrived and the Delphi type it could not become. }
  LBool := TJSONBool.Create(True);
  try
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Integer), LBool);
      end);
    Assert.IsTrue(LMsg.Contains('Integer'), 'the target type must be named; got: ' + LMsg);
    Assert.IsTrue(LMsg.Contains('TJSON'), 'the JSON kind must be named; got: ' + LMsg);
  finally
    LBool.Free;
  end;
end;

procedure TNullableRttiTests.RuntimeHelpersRejectNonNullableTypes;
var
  LMsg: string;
  LInt: Integer;
begin
  { Both guards run before the instance pointer is touched, so handing them a
    plain Integer is safe. }
  LInt := 0;
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.InstanceHasValue(TypeInfo(Integer), @LInt);
    end);
  Assert.IsTrue(LMsg.Contains('TNullable'),
    'the nullable guard must say what was expected; got: ' + LMsg);

  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.Presence(TypeInfo(Integer), @LInt);
    end);
  Assert.IsTrue(LMsg.Contains('TTriState'),
    'the tri-state guard must say what was expected; got: ' + LMsg);

  { A nil PTypeInfo is the one input whose name cannot be read, so the guard has
    to render it rather than dereference it while building the message. }
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.InstanceHasValue(nil, @LInt);
    end);
  Assert.IsTrue(LMsg.Contains('no type info'),
    'a nil type must render as such, not crash the message; got: ' + LMsg);
end;

procedure TNullableRttiTests.SetInstanceValueRejectsUncastableValue;
var
  LMsg: string;
  N: TNullable<Integer>;
  LLookAlike: TLookAlikeNullable;
begin
  LLookAlike := Default(TLookAlikeNullable);
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.SetInstanceValue(TypeInfo(TNullable<Integer>), @N,
        TValue.From<TLookAlikeNullable>(LLookAlike));
    end);
  Assert.IsTrue(LMsg.Contains('TLookAlikeNullable'),
    'the rejected source type must be named; got: ' + LMsg);
  Assert.IsTrue(N.IsNull, 'a rejected write must leave the nullable untouched');

end;

procedure TNullableRttiTests.SetInstanceValueMapsEmptyValueToNull;
var
  N: TNullable<Integer>;
  S: TNullable<string>;
  V: TValue;
begin
  { An empty TValue carries nothing to store, so the runtime path must land on
    null. TValue.Empty.TryCast into the inner type SUCCEEDS with a
    default-constructed value, so this behaviour only holds because of the
    explicit guard -- without it the instance reports HasValue for a value never
    supplied, which is the null-vs-value confusion the library exists to prevent. }
  N := TNullable<Integer>.Create(42);
  TNullableRtti.SetInstanceValue(TypeInfo(TNullable<Integer>), @N, TValue.Empty);
  Assert.IsTrue(N.IsNull, 'an empty TValue must produce null, not HasValue holding 0');

  { Agreement between the two layers is the point of the fix: the compile-time
    path already documented and implemented this mapping. }
  Assert.IsTrue(TNullableRtti.FromValue<Integer>(TValue.Empty).IsNull,
    'the compile-time layer maps an empty TValue to null');

  { A managed T must be released, not left pinned behind the null flag (I-7). }
  S := TNullable<string>.Create('pinned');
  TNullableRtti.SetInstanceValue(TypeInfo(TNullable<string>), @S, TValue.Empty);
  Assert.IsTrue(S.IsNull);
  Assert.AreEqual('', S.ValueOrDefault,
    'the stored value must be cleared, not just the has-value flag');

  { MakeNullable's own early-out is redundant rather than load-bearing -- it must still
    box a null either way. }
  V := TNullableRtti.MakeNullable(TypeInfo(TNullable<Integer>), TValue.Empty);
  Assert.IsFalse(TNullableRtti.InstanceHasValue(TypeInfo(TNullable<Integer>), V.GetReferenceToRawData),
    'MakeNullable must box a null for an empty TValue');

  { Every assertion above uses the UNTYPED TValue.Empty, which is what #17 pinned and what
    #32 deliberately left alone -- the guards moved from IsEmpty to TypeInfo = nil and
    TValue.Empty is the only shape with no TypeInfo, so none of this needed adjusting.
    TypedEmptyValuesStayPresent covers the other side. }
end;

procedure TNullableRttiTests.JSONToValueRejectsWrongKindForQuotedTargets;
var
  LNum: TJSONNumber;
  LStr: TJSONString;

  procedure AssertNames(const AMsg, ATypeName: string);
  begin
    Assert.IsTrue(AMsg.Contains(ATypeName), 'the target type must be named; got: ' + AMsg);
    Assert.IsTrue(AMsg.Contains('TJSON'), 'the JSON kind must be named; got: ' + AMsg);
  end;

begin
  { Each of these used to be a hard "as TJSONString" / "as TJSONBool" cast, so a
    number on the wire produced a raw EInvalidCast that escaped the unit's contract. }
  LNum := TJSONNumber.Create(1);
  try
    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(TDateTime), LNum);
      end), 'TDateTime');

    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(TDate), LNum);
      end), 'TDate');

    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(TTime), LNum);
      end), 'TTime');

    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(TRttiColor), LNum);
      end), 'TRttiColor');

    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(TGUID), LNum);
      end), 'TGUID');

    // Boolean expects a JSON bool; a number is a clean rejection, not a coercion.
    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Boolean), LNum);
      end), 'Boolean');
  finally
    LNum.Free;
  end;

  { A quoted "true" is likewise rejected rather than coerced -- this pins the
    deliberate decision NOT to widen what the decoder accepts. }
  LStr := TJSONString.Create('true');
  try
    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Boolean), LStr);
      end), 'Boolean');
  finally
    LStr.Free;
  end;
end;

procedure TNullableRttiTests.JSONToValueRejectsMalformedDateTimeAndGuidText;
var
  LStr: TJSONString;

  function MsgFor(ATypeInfo: PTypeInfo): string;
  begin
    Result := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(ATypeInfo, LStr);
      end);
  end;

begin
  { Right kind, unparseable content. These previously reached ISO8601ToDate /
    StrToDate / StrToTime / StringToGUID, all of which raise EConvertError -- a
    foreign class that escaped the unit just as EInvalidCast did. }
  LStr := TJSONString.Create('not-a-date');
  try
    Assert.IsTrue(MsgFor(TypeInfo(TDateTime)).Contains('TDateTime'), 'malformed ISO date-time must name the target');
    Assert.IsTrue(MsgFor(TypeInfo(TDate)).Contains('TDate'), 'malformed ISO date must name the target');
    Assert.IsTrue(MsgFor(TypeInfo(TTime)).Contains('TTime'), 'malformed ISO time must name the target');
    Assert.IsTrue(MsgFor(TypeInfo(TGUID)).Contains('TGUID'), 'malformed GUID must name the target');
  finally
    LStr.Free;
  end;

  // A GUID-shaped-but-invalid string must also be rejected cleanly.
  LStr := TJSONString.Create('{not-a-guid}');
  try
    Assert.IsTrue(MsgFor(TypeInfo(TGUID)).Contains('TGUID'), 'a malformed GUID body must raise cleanly');
  finally
    LStr.Free;
  end;
end;

procedure TNullableRttiTests.CompileTimeLayerWrapsTypeMismatches;
var
  LMsg: string;
begin
  { FromVariant already wrapped its failure; FromValue did not, so a TValue that
    cannot become T leaked EInvalidCast from the compile-time layer. }
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.FromValue<Integer>(TValue.From<string>('not-a-number'));
    end);
  Assert.IsTrue(LMsg.Contains('Integer'), 'the target type must be named; got: ' + LMsg);

  { The encode side of the GUID path: a GUID PTypeInfo paired with a TValue holding
    something else must not leak EInvalidCast either. }
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.ValueToJSON(TypeInfo(TGUID), TValue.From<Integer>(1)).Free;
    end);
  Assert.IsTrue(LMsg.Contains('TGUID'), 'the GUID encode guard must name the target; got: ' + LMsg);

  { Probe the remaining encode accessors: ValueToJSON reads the TValue through
    AsInt64 / AsExtended / AsString according to ATypeInfo, so a caller that pairs a
    PTypeInfo with a TValue of another kind exercises those. Unlike JSONToValue, this
    input comes from the serializer's own code rather than the wire, but I-14 admits
    no exceptions, so it is asserted here too. }
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.ValueToJSON(TypeInfo(Integer), TValue.From<string>('not-a-number')).Free;
    end);
  Assert.IsTrue(LMsg.Contains('Integer'), 'a mismatched integer encode must name the target; got: ' + LMsg);
end;

procedure TNullableRttiTests.JSONToValueRejectsContainersForScalarTargets;
var
  LObj: TJSONObject;
  LArr: TJSONArray;
  LNum: TJSONNumber;

  procedure AssertNames(const AMsg, ATypeName: string);
  begin
    Assert.IsTrue(AMsg.Contains(ATypeName), 'the target type must be named; got: ' + AMsg);
    Assert.IsTrue(AMsg.Contains('TJSON'), 'the JSON kind must be named; got: ' + AMsg);
  end;

begin
  { An object or an array has no scalar text: TJSONValue.Value returns ''. Before #29
    both were accepted, so a wrong-shaped payload became a PRESENT empty string rather
    than a rejection. }
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('x', TJSONNumber.Create(1));

    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(string), LObj);
      end), 'string');

    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Char), LObj);
      end), 'Char');
  finally
    LObj.Free;
  end;

  LArr := TJSONArray.Create;
  try
    LArr.Add(1);

    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(string), LArr);
      end), 'string');

    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Char), LArr);
      end), 'Char');
  finally
    LArr.Free;
  end;

  { An EMPTY container must be rejected for the same reason, not because its text
    happens to be empty -- the char branch would otherwise report "an empty JSON
    string" for something that was never a string. }
  LObj := TJSONObject.Create;
  try
    AssertNames(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Char), LObj);
      end), 'Char');
  finally
    LObj.Free;
  end;

  { The tolerated scalar coercion is NOT narrowed: a JSON number still decodes into a
    string field as its token text (#19's deliberate decision). This is the regression
    guard for the fix above. }
  LNum := TJSONNumber.Create(42);
  try
    Assert.AreEqual('42', TNullableRtti.JSONToValue(TypeInfo(string), LNum).AsString,
      'a JSON number must still decode into a string field as its token text');
    Assert.AreEqual('4', string(TNullableRtti.JSONToValue(TypeInfo(Char), LNum).AsType<Char>),
      'a JSON number must still decode into a char field as its first token character');
  finally
    LNum.Free;
  end;
end;

procedure TNullableRttiTests.RejectedDecodePreservesExistingValue;
var
  LObj: TJSONObject;
  LNullable: TNullableString;
  LTri: TTriStateString;
begin
  { The point of #29 is data preservation, not just the exception class: a rejected
    decode must leave the destination exactly as it was. Asserting only that something
    raised would still pass if the field had already been overwritten. }
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('x', TJSONNumber.Create(1));

    // Compile-time layer: the assignment never happens, so the old value survives.
    LNullable := 'original';
    try
      LNullable := TNullableRtti.FromJSON<string>(LObj);
      Assert.Fail('a JSON object must not decode into a TNullable<string>');
    except
      on E: ENullableConversion do
        ; // expected
    end;
    Assert.IsTrue(LNullable.HasValue, 'a rejected decode must not clear the nullable');
    Assert.AreEqual('original', LNullable.Value, 'a rejected decode must not overwrite the nullable');

    { Runtime tri-state layer -- the case the ticket was filed for. TriStateFromJSON
      evaluates JSONToValue BEFORE calling SetTriStateValue, so the raise happens
      before any field write. This pins that ordering. }
    LTri := 'original';
    try
      TNullableRtti.TriStateFromJSON(TypeInfo(TTriStateString), @LTri, LObj);
      Assert.Fail('a JSON object must not decode into a TTriState<string>');
    except
      on E: ENullableConversion do
        ; // expected
    end;
    Assert.IsTrue(LTri.HasValue, 'a rejected decode must leave the tri-state in the Value state');
    Assert.AreEqual('original', LTri.Value, 'a rejected decode must not overwrite the tri-state');
  finally
    LObj.Free;
  end;
end;

procedure TNullableRttiTests.JsonRoundTripExtendedBooleans;
var
  LBool: TNullable<Boolean>;
  LByte: TNullable<ByteBool>;
  LWord: TNullable<WordBool>;
  LLong: TNullable<LongBool>;
  J: TJSONValue;
begin
  { The contract this pins is EQUALITY across the round trip, which is the core guarantee
    (I-5) and the thing that was broken: the wire form was always correct, so asserting
    only `wire = true` passed throughout the defect. }

  LBool := True;
  J := TNullableRtti.ToJSON<Boolean>(LBool);
  try
    Assert.IsTrue(LBool.Equals(TNullableRtti.FromJSON<Boolean>(J)), 'Boolean must round-trip equal');
  finally
    J.Free;
  end;

  LByte := True;
  J := TNullableRtti.ToJSON<ByteBool>(LByte);
  try
    Assert.IsTrue(J is TJSONBool, 'ByteBool must map to a JSON bool');
    Assert.IsTrue(LByte.Equals(TNullableRtti.FromJSON<ByteBool>(J)), 'ByteBool must round-trip equal');
  finally
    J.Free;
  end;

  LWord := True;
  J := TNullableRtti.ToJSON<WordBool>(LWord);
  try
    Assert.IsTrue(LWord.Equals(TNullableRtti.FromJSON<WordBool>(J)), 'WordBool must round-trip equal');
  finally
    J.Free;
  end;

  LLong := True;
  J := TNullableRtti.ToJSON<LongBool>(LLong);
  try
    Assert.IsTrue(LLong.Equals(TNullableRtti.FromJSON<LongBool>(J)), 'LongBool must round-trip equal');
  finally
    J.Free;
  end;

  // False must survive too -- it is 0 in every one of the four types.
  LLong := False;
  J := TNullableRtti.ToJSON<LongBool>(LLong);
  try
    Assert.IsTrue(LLong.Equals(TNullableRtti.FromJSON<LongBool>(J)), 'LongBool False must round-trip equal');
  finally
    J.Free;
  end;
end;

procedure TNullableRttiTests.DecodedBooleanUsesTheTypesOwnTrue;
var
  LJSON: TJSONBool;

  { Compares the decoded ordinal against the one the COMPILER produces for that type,
    rather than against a literal. A literal -1 here would re-state the implementation
    instead of checking it, and would go stale if a compiler ever changed the convention. }
  procedure AssertCanonical(ATypeInfo: PTypeInfo; AExpected: Int64; const AName: string);
  var
    LDecoded: Int64;
  begin
    LDecoded := TNullableRtti.JSONToValue(ATypeInfo, LJSON).AsOrdinal;
    Assert.IsTrue(LDecoded = AExpected,
      Format('%s: decoded True must be the ordinal the compiler uses (%d), got %d',
             [AName, AExpected, LDecoded]));
  end;

begin
  { Equality alone is not a sufficient guard. The RTL comparer for these types is bitwise,
    so equality catches today's defect -- but a future change that made the comparer
    semantic would let a wrong representation pass unnoticed while still being wrong on
    the wire for anything that reads the bits (a Windows BOOL handed to an API, a record
    compared with Move/CompareMem). Assert the representation directly. }
  LJSON := TJSONBool.Create(True);
  try
    AssertCanonical(TypeInfo(Boolean),  TValue.From<Boolean>(True).AsOrdinal,  'Boolean');
    AssertCanonical(TypeInfo(ByteBool), TValue.From<ByteBool>(True).AsOrdinal, 'ByteBool');
    AssertCanonical(TypeInfo(WordBool), TValue.From<WordBool>(True).AsOrdinal, 'WordBool');
    AssertCanonical(TypeInfo(LongBool), TValue.From<LongBool>(True).AsOrdinal, 'LongBool');
  finally
    LJSON.Free;
  end;

  // And False is 0 everywhere, which the fix must not have disturbed.
  LJSON := TJSONBool.Create(False);
  try
    AssertCanonical(TypeInfo(Boolean),  0, 'Boolean False');
    AssertCanonical(TypeInfo(ByteBool), 0, 'ByteBool False');
    AssertCanonical(TypeInfo(WordBool), 0, 'WordBool False');
    AssertCanonical(TypeInfo(LongBool), 0, 'LongBool False');
  finally
    LJSON.Free;
  end;
end;

procedure TNullableRttiTests.VariantConversionsHonourTheErrorContract;
var
  N: TNullable<Integer>;
  LMsg: string;
begin
  { A variant ARRAY is the case that broke the Try contract: TValue.FromVariant raises
    before TryAsType can report False, so the one call meant to make this safe was the
    leak. A Try function that raises is the worst shape of the defect -- the caller has
    explicitly asked not to be raised at. }
  Assert.IsFalse(TNullableRtti.TryFromVariant<Integer>(VarArrayOf([1, 2]), N),
    'a variant array must return False, not raise');
  Assert.IsTrue(N.IsNull, 'the out nullable must be null after a rejected array');

  { A variant of a type that cannot box either -- a different EVariantError path from the
    array, so worth covering separately rather than assuming one stands for both. }
  N := 7;
  Assert.IsFalse(TNullableRtti.TryFromVariant<Integer>(VarArrayCreate([0, 1], varVariant), N),
    'a variant array of variants must also return False');
  Assert.IsTrue(N.IsNull, 'a rejected conversion must leave the output null, not the prior value');

  // The raising counterpart must name both sides, per I-14.
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.FromVariant<Integer>(VarArrayOf([1, 2]));
    end);
  Assert.IsTrue(LMsg.Contains('Integer'), 'FromVariant must name the target type; got: ' + LMsg);

  { ToVariant for a T no Variant type represents. TGUID is the only declared alias in that
    position, and the capability is deliberately NOT added (see the decision recorded on
    ToVariant) -- so the contract being asserted is a clean refusal, not a conversion. }
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.ToVariant<TGUID>(TNullable<TGUID>.Create(StringToGUID('{11111111-1111-1111-1111-111111111111}')));
    end);
  Assert.IsTrue(LMsg.Contains('TGUID'), 'ToVariant must name the type it cannot represent; got: ' + LMsg);

  // A null nullable must still map to Variants.Null even for that type -- no raise.
  Assert.IsTrue(VarIsNull(TNullableRtti.ToVariant<TGUID>(TNullable<TGUID>.Null)),
    'a null TNullable<TGUID> must still map to Variants.Null');
end;

procedure TNullableRttiTests.VariantRoundTripsEveryConvertibleAlias;
begin
  { Pins the OTHER side of the decision above: TGUID is the only declared alias that cannot
    make the trip, so every one of the rest must. Without this the refusal could quietly
    widen to types that used to work. The extended Booleans go via a Boolean Variant, and
    only compare equal because of the normalisation added for #41. }
  TVariantTrip<string>.Run('string', 'alpha');
  TVariantTrip<Boolean>.Run('Boolean', True);
  TVariantTrip<Integer>.Run('Integer', 7);
  TVariantTrip<Int64>.Run('Int64', Int64(7));
  TVariantTrip<Single>.Run('Single', Single(1.5));
  TVariantTrip<Double>.Run('Double', 1.5);
  TVariantTrip<Currency>.Run('Currency', 1.25);
  TVariantTrip<TDate>.Run('TDate', EncodeDate(2026, 1, 2));
  TVariantTrip<TTime>.Run('TTime', EncodeTime(1, 2, 3, 0));
  TVariantTrip<TDateTime>.Run('TDateTime', EncodeDateTime(2026, 1, 2, 3, 4, 5, 0));
  TVariantTrip<ByteBool>.Run('ByteBool', ByteBool(True));
  TVariantTrip<WordBool>.Run('WordBool', WordBool(True));
  TVariantTrip<LongBool>.Run('LongBool', LongBool(True));

  // And null still round-trips as null for each shape of T.
  Assert.IsTrue(TNullableRtti.FromVariant<Integer>(TNullableRtti.ToVariant<Integer>(TNullable<Integer>.Null)).IsNull,
    'a null value type must round-trip as null');
  Assert.IsTrue(TNullableRtti.FromVariant<string>(TNullableRtti.ToVariant<string>(TNullable<string>.Null)).IsNull,
    'a null managed type must round-trip as null');
end;

procedure TNullableRttiTests.NarrowingConversionsAreRejected;
var
  LMsg: string;
  N: TNullable<Integer>;
  LByte: TNullable<Byte>;
  LU64: TNullable<UInt64>;
  LI64: TNullable<Int64>;
  LNum: TJSONNumber;
  LVar: Variant;
begin
  { The four cases #26 reported, each asserted on BOTH halves: that it raises, and that
    nothing was stored. Asserting only the exception would still pass if the wrapped value
    had already been written, which is the defect itself -- it raised nothing and the
    nullable reported HasValue for a number the caller never supplied. }

  { Runtime setter. An Int64 straight from a JSON parser is the realistic source, and
    2147483648 is one past High(Integer). }
  N := TNullable<Integer>.Create(7);
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.SetInstanceValue(TypeInfo(TNullable<Integer>), @N, TValue.From<Int64>(2147483648));
    end);
  Assert.IsTrue(LMsg.Contains('2147483648') and LMsg.Contains('Integer'),
    'the rejected value and the target must both be named; got: ' + LMsg);
  Assert.AreEqual(7, N.Value, 'the prior value must survive a rejected narrowing write');

  // Compile-time TValue unbox.
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.FromValue<Byte>(TValue.From<Integer>(256));
    end);
  Assert.IsTrue(LMsg.Contains('256') and LMsg.Contains('Byte'), 'got: ' + LMsg);

  { Variant unbox, raising and non-raising. The Try form must report False rather than
    raise -- and must not hand back a nullable holding the wrapped 0. }
  LVar := 256;
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.FromVariant<Byte>(LVar);
    end);
  Assert.IsTrue(LMsg.Contains('256') and LMsg.Contains('Byte'), 'got: ' + LMsg);
  LByte := 9;
  Assert.IsFalse(TNullableRtti.TryFromVariant<Byte>(LVar, LByte),
    'TryFromVariant must report False for a value that does not fit');
  Assert.IsTrue(LByte.IsNull, 'a rejected Try must leave the output null, not holding a wrapped 0');

  // JSON decode into a declared subrange -- the gap #8 left behind.
  LNum := TJSONNumber.Create(13);
  try
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.FromJSON<TRttiMonth>(LNum);
      end);
    Assert.IsTrue(LMsg.Contains('13') and LMsg.Contains('TRttiMonth'), 'got: ' + LMsg);
  finally
    LNum.Free;
  end;

  { Not in the ticket's table but the same defect, found while measuring it: the two
    64-bit types wrap into EACH OTHER. High(UInt64) cast to Int64 stored -1, and Int64 -1
    cast to UInt64 stored 18446744073709551615 -- a sign reinterpretation reported as a
    successful conversion. Both are now refused. }
  LI64 := 5;
  Assert.IsFalse(TNullableRtti.TryFromVariant<Int64>(Variant(High(UInt64)), LI64),
    'High(UInt64) must not become Int64 -1');
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.FromValue<UInt64>(TValue.From<Int64>(-1));
    end);
  Assert.IsTrue(LMsg.Contains('-1') and LMsg.Contains('UInt64'),
    'a negative must not become a huge UInt64; got: ' + LMsg);

  { And the guard must not have swallowed the legitimate extremes of those same types --
    the whole range has to stay usable, or the fix is worse than the defect. }
  LU64 := TNullableRtti.FromValue<UInt64>(TValue.From<UInt64>(High(UInt64)));
  Assert.IsTrue(LU64.Value = High(UInt64), 'High(UInt64) must still store exactly');
  LI64 := TNullableRtti.FromValue<Int64>(TValue.From<Int64>(Low(Int64)));
  Assert.IsTrue(LI64.Value = Low(Int64), 'Low(Int64) must still store exactly');

  { A target the bounds reader has no bounds for must be handed to the RTL untouched
    rather than refused. An Integer widening into a TNullable<Double> is that case, and it
    is the one that proves the check DECLINES TO DECIDE outside the integer family instead
    of rejecting by default -- the ticket's "do not widen what is accepted" cuts both
    ways, and a bounds reader that answered for tkFloat would break this. }
  Assert.AreEqual(Extended(3), Extended(TNullableRtti.FromValue<Double>(TValue.From<Integer>(3)).Value), 1E-9,
    'an Integer must still widen into a TNullable<Double>');
end;

procedure TNullableRttiTests.DeclaredSubrangesUseTheirDeclaredBounds;
var
  LMonth: TNullable<TRttiMonth>;
  LNeg: TNullable<TRttiSignedSmall>;
  LMid: TNullable<TRttiMidRange>;
  N: TNullable<TRttiMonth>;
begin
  { The distinction this ticket turns on. A 1..12 is STORED in an unsigned byte, so the
    storage width accepts 13 and 200 alike; only the DECLARED bounds reject them. Both ends
    of each declaration must still be accepted, or the check has merely replaced silent
    corruption with a false refusal.

    Driven through FromValue rather than JSON here so the TValue path carries the check
    too -- the JSON path is covered by OrdinalRangeEndsAndOverflowsAreChecked. }
  LMonth := TNullableRtti.FromValue<TRttiMonth>(TValue.From<Integer>(1));
  Assert.AreEqual(1, Integer(LMonth.Value), 'the declared low end must be accepted');
  LMonth := TNullableRtti.FromValue<TRttiMonth>(TValue.From<Integer>(12));
  Assert.AreEqual(12, Integer(LMonth.Value), 'the declared high end must be accepted');

  Assert.WillRaise(
    procedure
    begin
      TNullableRtti.FromValue<TRttiMonth>(TValue.From<Integer>(0));
    end,
    ENullableConversion, 'one below the declared low end must be rejected');
  Assert.WillRaise(
    procedure
    begin
      TNullableRtti.FromValue<TRttiMonth>(TValue.From<Integer>(13));
    end,
    ENullableConversion, 'one above the declared high end must be rejected');

  { A subrange whose low end is NEGATIVE, which reaches the signed arm of the bounds
    reader -- the unsigned arm would read -5 back as 4294967291 and accept anything. }
  LNeg := TNullableRtti.FromValue<TRttiSignedSmall>(TValue.From<Integer>(-5));
  Assert.AreEqual(-5, Integer(LNeg.Value));
  LNeg := TNullableRtti.FromValue<TRttiSignedSmall>(TValue.From<Integer>(5));
  Assert.AreEqual(5, Integer(LNeg.Value));
  Assert.WillRaise(
    procedure
    begin
      TNullableRtti.FromValue<TRttiSignedSmall>(TValue.From<Integer>(-6));
    end,
    ENullableConversion);
  Assert.WillRaise(
    procedure
    begin
      TNullableRtti.FromValue<TRttiSignedSmall>(TValue.From<Integer>(6));
    end,
    ENullableConversion);

  { A subrange that does not start at zero, so a "0..Max" shortcut would pass it. }
  LMid := TNullableRtti.FromValue<TRttiMidRange>(TValue.From<Integer>(200));
  Assert.AreEqual(200, Integer(LMid.Value));
  Assert.WillRaise(
    procedure
    begin
      TNullableRtti.FromValue<TRttiMidRange>(TValue.From<Integer>(199));
    end,
    ENullableConversion, '199 is outside a declared 200..300');

  { The runtime setter reaches the same bounds through the same routine -- pinned here so
    the two layers cannot drift apart, which is what "one checked routine" buys. }
  N := TNullable<TRttiMonth>.Create(6);
  Assert.WillRaise(
    procedure
    begin
      TNullableRtti.SetInstanceValue(TypeInfo(TNullable<TRttiMonth>), @N, TValue.From<Integer>(13));
    end,
    ENullableConversion, 'the runtime setter must range-check a subrange too');
  Assert.AreEqual(6, Integer(N.Value), 'and leave the destination alone');
end;

procedure TNullableRttiTests.OrdinalRangeEndsAndOverflowsAreChecked;

  { Both helpers decode a literal numeric TOKEN, so the extremes that no Delphi integer
    literal can express on both sides of the comparison -- High(UInt64), one past it --
    are reachable by the same code path as the small cases. }
  procedure Accepts(ATypeInfo: PTypeInfo; const AToken: string);
  var
    LNum: TJSONNumber;
    LDecoded: TValue;
    LU: UInt64;
    LI: Int64;
  begin
    LNum := TJSONNumber.Create(AToken);
    try
      LDecoded := TNullableRtti.JSONToValue(ATypeInfo, LNum);
      { Compared back against the token rather than merely asserting that nothing raised.
        A truncating decode raises nothing -- that IS the defect -- so an exception-only
        check would have passed throughout. }
      if TryStrToUInt64(AToken, LU) and (LU > UInt64(High(Int64))) then
        Assert.AreEqual(AToken, UIntToStr(LDecoded.AsUInt64),
          GetTypeName(ATypeInfo) + ': ' + AToken + ' must decode to exactly itself')
      else
      begin
        Assert.IsTrue(TryStrToInt64(AToken, LI), 'the test token must itself parse: ' + AToken);
        Assert.IsTrue(LDecoded.AsOrdinal = LI,
          GetTypeName(ATypeInfo) + ': ' + AToken + ' must decode to exactly itself, got ' +
          IntToStr(LDecoded.AsOrdinal));
      end;
    finally
      LNum.Free;
    end;
  end;

  procedure Rejects(ATypeInfo: PTypeInfo; const AToken: string);
  var
    LNum: TJSONNumber;
  begin
    LNum := TJSONNumber.Create(AToken);
    try
      Assert.WillRaise(
        procedure
        begin
          TNullableRtti.JSONToValue(ATypeInfo, LNum);
        end,
        ENullableConversion,
        GetTypeName(ATypeInfo) + ': ' + AToken + ' must be rejected, not truncated');
    finally
      LNum.Free;
    end;
  end;

begin
  { Both ends of every ordinal range this unit decodes, and one step outside each end.
    The ends are where an off-by-one in the bounds reader hides: a check that used < where
    it meant <= still rejects only one value, and only the extreme one. }
  Accepts(TypeInfo(ShortInt), '-128');     Accepts(TypeInfo(ShortInt), '127');
  Rejects(TypeInfo(ShortInt), '-129');     Rejects(TypeInfo(ShortInt), '128');

  Accepts(TypeInfo(Byte), '0');            Accepts(TypeInfo(Byte), '255');
  Rejects(TypeInfo(Byte), '-1');           Rejects(TypeInfo(Byte), '256');

  Accepts(TypeInfo(SmallInt), '-32768');   Accepts(TypeInfo(SmallInt), '32767');
  Rejects(TypeInfo(SmallInt), '-32769');   Rejects(TypeInfo(SmallInt), '32768');

  Accepts(TypeInfo(Word), '0');            Accepts(TypeInfo(Word), '65535');
  Rejects(TypeInfo(Word), '-1');           Rejects(TypeInfo(Word), '65536');

  Accepts(TypeInfo(Integer), '-2147483648'); Accepts(TypeInfo(Integer), '2147483647');
  Rejects(TypeInfo(Integer), '-2147483649'); Rejects(TypeInfo(Integer), '2147483648');

  { Cardinal is the reason #8 would not read TTypeData.MaxValue at all: its declared
    maximum arrives through a signed Integer field as -1. Both ends must decode. }
  Accepts(TypeInfo(Cardinal), '0');        Accepts(TypeInfo(Cardinal), '4294967295');
  Rejects(TypeInfo(Cardinal), '-1');       Rejects(TypeInfo(Cardinal), '4294967296');

  { The 64-bit pair. One step outside either end of these is refused by the string parser
    rather than by the bounds check -- still ENullableConversion, and still not a wrap. }
  Accepts(TypeInfo(Int64), '-9223372036854775808'); Accepts(TypeInfo(Int64), '9223372036854775807');
  Rejects(TypeInfo(Int64), '-9223372036854775809'); Rejects(TypeInfo(Int64), '9223372036854775808');

  Accepts(TypeInfo(UInt64), '0');          Accepts(TypeInfo(UInt64), '18446744073709551615');
  Rejects(TypeInfo(UInt64), '-1');         Rejects(TypeInfo(UInt64), '18446744073709551616');

  { Declared subranges through the JSON path, including the two whose maxima do not fit a
    signed reading of their own type data. }
  Accepts(TypeInfo(TRttiMonth), '1');      Accepts(TypeInfo(TRttiMonth), '12');
  Rejects(TypeInfo(TRttiMonth), '0');      Rejects(TypeInfo(TRttiMonth), '13');

  Accepts(TypeInfo(TRttiMidRange), '200'); Accepts(TypeInfo(TRttiMidRange), '300');
  Rejects(TypeInfo(TRttiMidRange), '199'); Rejects(TypeInfo(TRttiMidRange), '301');

  Accepts(TypeInfo(TRttiBigCardinal), '0'); Accepts(TypeInfo(TRttiBigCardinal), '3000000000');
  Rejects(TypeInfo(TRttiBigCardinal), '-1'); Rejects(TypeInfo(TRttiBigCardinal), '3000000001');

  { An Int64 SUBRANGE is declarable and had the identical defect -- measured, 20000000000
    cast into a declared 0..10000000000 and stored 20000000000. }
  Accepts(TypeInfo(TRttiBigInt64), '0');   Accepts(TypeInfo(TRttiBigInt64), '10000000000');
  Rejects(TypeInfo(TRttiBigInt64), '-1');  Rejects(TypeInfo(TRttiBigInt64), '10000000001');
end;

procedure TNullableRttiTests.RejectedNarrowingPreservesDestination;
var
  N: TNullable<Integer>;
  LTri: TTriStateInteger;
  LNum: TJSONNumber;
begin
  { Data preservation, asserted separately from the exception for the same reason #29's
    equivalent is: a rejected write that had already stored the wrapped value would still
    raise, and an exception-only test could not tell the two apart. Confirmed rather than
    assumed -- both raises in SetInstanceValue happen before any field is touched, and
    SetTriStateValue writes FIsSet only after the nested write returns. }
  N := TNullable<Integer>.Create(4242);
  try
    TNullableRtti.SetInstanceValue(TypeInfo(TNullable<Integer>), @N, TValue.From<Int64>(2147483648));
    Assert.Fail('a narrowing write must not be accepted');
  except
    on E: ENullableConversion do
      ; // expected
  end;
  Assert.IsTrue(N.HasValue, 'a rejected narrowing write must not clear the nullable');
  Assert.AreEqual(4242, N.Value, 'a rejected narrowing write must not overwrite the nullable');

  { A NULL destination must also be left null rather than becoming a present wrapped
    value -- the opposite starting state, and the one a serializer actually begins from. }
  N := TNullable<Integer>.Null;
  try
    TNullableRtti.SetInstanceValue(TypeInfo(TNullable<Integer>), @N, TValue.From<Int64>(-2147483649));
    Assert.Fail('a narrowing write must not be accepted');
  except
    on E: ENullableConversion do
      ; // expected
  end;
  Assert.IsTrue(N.IsNull, 'a rejected narrowing write must leave a null destination null');

  { Tri-state: the state must stay Value with the old contents, not slide to Null or
    Unset, and not claim presence over a value that was never written. }
  LTri := 1234;
  LNum := TJSONNumber.Create(Int64(2147483648));
  try
    try
      TNullableRtti.TriStateFromJSON(TypeInfo(TTriStateInteger), @LTri, LNum);
      Assert.Fail('a narrowing decode must not reach the tri-state');
    except
      on E: ENullableConversion do
        ; // expected
    end;
  finally
    LNum.Free;
  end;
  Assert.IsTrue(TNullableRtti.Presence(TypeInfo(TTriStateInteger), @LTri) = tspValue,
    'a rejected narrowing decode must leave the tri-state in the Value state');
  Assert.AreEqual(1234, LTri.Value, 'and must not overwrite its contents');
end;

procedure TNullableRttiTests.IntegerSubrangesEncodeTheirDeclaredValue;

  { Encode, assert the TOKEN, then decode the very node that was emitted. Asserting the
    token matters as much as the round trip: the value a consumer outside Delphi reads is
    the token, and after #26 the round trip would RAISE on a corrupt one rather than return
    a wrong value -- so a round-trip-only check would report "it raises" and never say that
    what went on the wire was -1294967296. }
  procedure EncodesAndRoundTrips(ATypeInfo: PTypeInfo; AOrdinal: Int64; const AToken: string);
  var
    LJson: TJSONValue;
  begin
    LJson := TNullableRtti.ValueToJSON(ATypeInfo, TValue.FromOrdinal(ATypeInfo, AOrdinal));
    try
      Assert.AreEqual(AToken, LJson.ToJSON,
        GetTypeName(ATypeInfo) + ': ' + AToken + ' must encode as itself');
      Assert.IsTrue(TNullableRtti.JSONToValue(ATypeInfo, LJson).AsOrdinal = AOrdinal,
        GetTypeName(ATypeInfo) + ': ' + AToken + ' must survive this unit''s own round trip');
    finally
      LJson.Free;
    end;
  end;

  procedure RefusesSourceKind(const AWhat: string; const AValue: TValue);
  var
    LMsg: string;
  begin
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.ValueToJSON(TypeInfo(Integer), AValue).Free;
      end);
    Assert.IsTrue(LMsg.Contains('Integer'),
      AWhat + ': an integer target must still name itself when refusing; got: ' + LMsg);
  end;

begin
  { The reported case, both ends. Only the maximum was corrupt -- 0 encoded correctly all
    along -- so covering the maximum alone would not show that the low end still works. }
  EncodesAndRoundTrips(TypeInfo(TRttiBigCardinal), 3000000000, '3000000000');
  EncodesAndRoundTrips(TypeInfo(TRttiBigCardinal), 0, '0');

  { Plain Cardinal was never affected, because AsInt64 names it explicitly. Pinned so the
    new accessor cannot regress the one case that was already right. }
  EncodesAndRoundTrips(TypeInfo(Cardinal), 4294967295, '4294967295');
  EncodesAndRoundTrips(TypeInfo(Cardinal), 0, '0');

  { A signed subrange reaches the signed OrdTypes, where a careless unsigned read would
    turn -5 into 4294967291. Both ends again. }
  EncodesAndRoundTrips(TypeInfo(TRttiSignedSmall), -5, '-5');
  EncodesAndRoundTrips(TypeInfo(TRttiSignedSmall), 5, '5');

  { The remaining storage widths, so a change to the accessor cannot break one of the five
    that were correct while fixing the sixth. }
  EncodesAndRoundTrips(TypeInfo(ShortInt), -128, '-128');
  EncodesAndRoundTrips(TypeInfo(Byte), 255, '255');
  EncodesAndRoundTrips(TypeInfo(SmallInt), -32768, '-32768');
  EncodesAndRoundTrips(TypeInfo(Word), 65535, '65535');
  EncodesAndRoundTrips(TypeInfo(Integer), -2147483648, '-2147483648');
  EncodesAndRoundTrips(TypeInfo(Integer), 2147483647, '2147483647');
  EncodesAndRoundTrips(TypeInfo(TRttiMonth), 1, '1');
  EncodesAndRoundTrips(TypeInfo(TRttiMonth), 12, '12');

  { The tkInt64 branch needed no change, which was MEASURED rather than reasoned -- an
    Int64 subrange matches neither of AsInt64's identity tests and comes back exact through
    the conversion path. Pinned here because "we checked and it was fine" is worth exactly
    as much as the test that keeps it fine. }
  EncodesAndRoundTrips(TypeInfo(TRttiBigInt64), 10000000000, '10000000000');
  EncodesAndRoundTrips(TypeInfo(TRttiBigInt64), 0, '0');

  { I-14, and the guard that makes the fix safe rather than merely correct. AsOrdinal
    accepts tkChar, tkWChar and tkEnumeration where AsInt64 refuses them, so reading the
    value through it UNCONDITIONALLY would have started encoding a Char, an enum or a
    Boolean paired with an integer PTypeInfo as a plain number instead of raising. These
    four are the assertions that would have caught that; the string case alone -- which is
    all CompileTimeLayerWrapsTypeMismatches covers -- would not have, since AsOrdinal
    refuses a string too. }
  RefusesSourceKind('Char', TValue.From<Char>('A'));
  RefusesSourceKind('AnsiChar', TValue.From<AnsiChar>('A'));
  RefusesSourceKind('enum', TValue.From<TRttiColor>(rcGreen));
  RefusesSourceKind('Boolean', TValue.From<Boolean>(True));
end;

procedure TNullableRttiTests.UnquotedNumberIsRefusedByQuotedTargets;
var
  LNum: TJSONNumber;
  LStr: TJSONString;
  LTime: TNullable<TTime>;

  { Names the kind as TJSONNumber specifically. JSONToValueRejectsWrongKindForQuotedTargets
    asserts only that the message contains "TJSON", which a TJSONString also satisfies --
    so it could not tell "refused because it is a number" from "refused as something else".
    That distinction is the whole point here. }
  procedure RefusesNumber(ATypeInfo: PTypeInfo);
  var
    LMsg: string;
  begin
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(ATypeInfo, LNum);
      end);
    Assert.IsTrue(LMsg.Contains('TJSONNumber'),
      GetTypeName(ATypeInfo) + ': the refusal must name TJSONNumber; got: ' + LMsg);
    Assert.IsTrue(LMsg.Contains(GetTypeName(ATypeInfo)),
      GetTypeName(ATypeInfo) + ': the refusal must name the target; got: ' + LMsg);
  end;

begin
  { 13 is chosen deliberately: it is the value the ticket measured decoding into a TTime as
    13:00:00. A smaller number would have been refused by the ISO parsers anyway and would
    have hidden the defect behind a plausible-looking exception. }
  LNum := TJSONNumber.Create(13);
  try
    RefusesNumber(TypeInfo(TDateTime));
    RefusesNumber(TypeInfo(TDate));
    RefusesNumber(TypeInfo(TTime));
    RefusesNumber(TypeInfo(TRttiColor));
    RefusesNumber(TypeInfo(TGUID));

    { The same case at VALUE level, through the compile-time layer. The assertions above
      prove an exception is raised; this one proves no value arrives -- which is what the
      defect actually produced on three of the four versions, silently and with HasValue
      set. A destination that already holds a value must keep it. }
    LTime := EncodeTime(9, 30, 0, 0);
    try
      LTime := TNullableRtti.FromJSON<TTime>(LNum);
      Assert.Fail('an unquoted 13 must not decode into a TTime as 13:00:00');
    except
      on E: ENullableConversion do
        ; // expected
    end;
    Assert.IsTrue(LTime.HasValue, 'a refused decode must not clear the nullable');
    Assert.AreEqual(Extended(EncodeTime(9, 30, 0, 0)), Extended(LTime.Value), 1E-5,
      'a refused decode must not overwrite the nullable');
  finally
    LNum.Free;
  end;

  { The other half of the asymmetry, in one place: a QUOTED number is still accepted by a
    NUMERIC target, because NumericText tests TJSONNumber first and the #7 tolerance was
    never affected by the hierarchy. JsonDecodeToleratesQuotedNumerics covers that
    tolerance in full; this is the one assertion that keeps the two rules side by side, so
    tightening StringText cannot be mistaken for a licence to tighten NumericText. }
  LStr := TJSONString.Create('42');
  try
    Assert.AreEqual(42, TNullableRtti.FromJSON<Integer>(LStr).Value,
      'a quoted number must still decode into a numeric target');
  finally
    LStr.Free;  // FromJSON does not take ownership (I-10)
  end;
end;

procedure TNullableRttiTests.TypedEmptyValuesStayPresent;
var
  LBytes: TNullable<TRttiBytes>;
  LObj: TNullable<TObject>;
  LIntf: TNullable<IInterface>;
  LStr: TNullable<string>;
  LTriBytes: TTriState<TRttiBytes>;
  LTriObj: TTriState<TObject>;
  LBoxed: TValue;
  LEmptyBytes: TRttiBytes;
begin
  LEmptyBytes := nil;

  { The reported case. A present empty TBytes went through its OWN round trip and came back
    absent, because IsEmpty is True for a zero-length dynamic array. "Absent" and "empty"
    are different facts and the TValue boundary can carry both, since TValue.Empty is the
    only shape with no TypeInfo at all. }
  LBytes := TNullableRtti.FromValue<TRttiBytes>(
    TNullableRtti.ToValue<TRttiBytes>(TNullable<TRttiBytes>.Create(LEmptyBytes)));
  Assert.IsTrue(LBytes.HasValue, 'a present empty dynamic array must survive the TValue round trip');
  { Length returns NativeInt, so a literal 0 cannot be inferred against it (E2532). }
  Assert.IsTrue(Length(LBytes.Value) = 0, 'and must still be empty');

  { A nil object reference and a nil interface reach the same GetIsEmpty arms, so they had
    the identical defect. The interface case matters most: TTriState<IInterface> is what the
    counted-reference work in #24 exercises, and a nil interface silently becoming null
    there would be a release the caller never asked for. }
  LObj := TNullableRtti.FromValue<TObject>(
    TNullableRtti.ToValue<TObject>(TNullable<TObject>.Create(nil)));
  Assert.IsTrue(LObj.HasValue, 'a present nil object reference must survive the round trip');
  Assert.IsTrue(LObj.Value = nil, 'and must still be nil');

  LIntf := TNullableRtti.FromValue<IInterface>(
    TNullableRtti.ToValue<IInterface>(TNullable<IInterface>.Create(nil)));
  Assert.IsTrue(LIntf.HasValue, 'a present nil interface must survive the round trip');
  Assert.IsTrue(LIntf.Value = nil, 'and must still be nil');

  { The empty STRING is here to pin that it was NEVER affected, contradicting the ticket:
    GetIsEmpty answers by TypeKind and the string kinds fall through to False. Asserted so a
    future reader does not go looking for a defect that was not there, and so a change to
    the guard cannot quietly start treating '' as absent. }
  LStr := TNullableRtti.FromValue<string>(
    TNullableRtti.ToValue<string>(TNullable<string>.Create('')));
  Assert.IsTrue(LStr.HasValue, 'an empty string was always a value and must stay one');
  Assert.AreEqual('', LStr.Value);

  { The tri-state path is where this mattered most. An empty collection arriving as an
    explicit null on a PATCH surface means "clear this attribute" -- the destructive
    reading of the same bytes. }
  TNullableRtti.SetTriStateValue(TypeInfo(TTriState<TRttiBytes>), @LTriBytes,
    TValue.From<TRttiBytes>(LEmptyBytes));
  Assert.IsTrue(TNullableRtti.Presence(TypeInfo(TTriState<TRttiBytes>), @LTriBytes) = tspValue,
    'a present empty dynamic array must be the Value state, not Null');

  TNullableRtti.SetTriStateValue(TypeInfo(TTriState<TObject>), @LTriObj, TValue.From<TObject>(nil));
  Assert.IsTrue(TNullableRtti.Presence(TypeInfo(TTriState<TObject>), @LTriObj) = tspValue,
    'a present nil object must be the Value state, not Null');

  { MakeNullable shares the guard and must agree with SetInstanceValue rather than skipping
    the write -- the asymmetry the ticket flagged as being on this path too. }
  LBoxed := TNullableRtti.MakeNullable(TypeInfo(TNullable<TRttiBytes>), TValue.From<TRttiBytes>(LEmptyBytes));
  Assert.IsTrue(TNullableRtti.InstanceHasValue(TypeInfo(TNullable<TRttiBytes>), LBoxed.GetReferenceToRawData),
    'MakeNullable must box a typed empty as a VALUE');

  { And the untyped case must still be null through the same member, so the two readings of
    "empty" stay distinguishable at every entry point (#17). }
  LBoxed := TNullableRtti.MakeNullable(TypeInfo(TNullable<TRttiBytes>), TValue.Empty);
  Assert.IsFalse(TNullableRtti.InstanceHasValue(TypeInfo(TNullable<TRttiBytes>), LBoxed.GetReferenceToRawData),
    'MakeNullable must still box a null for the untyped TValue.Empty');
  Assert.IsTrue(TNullableRtti.FromValue<TRttiBytes>(TValue.Empty).IsNull,
    'TValue.Empty must still mean null for a type whose empty value is now a value');
end;

procedure TNullableRttiTests.TypedEmptyCannotSatisfyAnUnrelatedTarget;
var
  LMsg: string;
  N: TNullable<Integer>;
  LEmptyBytes: TRttiBytes;
begin
  { The consequence of letting a typed empty past the guard, and it is NOT theoretical --
    measured by flipping the one parameter back. TValue.TryCast and TryAsType take an
    EmptyAsAnyType flag that DEFAULTS TO TRUE, under which an IsEmpty source converts
    successfully to a zeroed value of ANY target type. With the default left in place, a nil
    TBytes stored into a TNullable<Integer> as 0 with HasValue set, and SetInstanceValue
    OVERWROTE a destination holding 42 with that 0 -- the same silent corruption #26 was
    filed for, reintroduced through #32's own guard. The checked conversion passes False. }
  LEmptyBytes := nil;

  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.FromValue<Integer>(TValue.From<TRttiBytes>(LEmptyBytes));
    end);
  Assert.IsTrue(LMsg.Contains('Integer'),
    'an empty dynamic array must be refused by an Integer target, not zeroed into it; got: ' + LMsg);

  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.FromValue<Integer>(TValue.From<TObject>(nil));
    end);
  Assert.IsTrue(LMsg.Contains('Integer'),
    'a nil object must be refused by an Integer target; got: ' + LMsg);

  { And the destination survives, which is what the EmptyAsAnyType default destroyed. }
  N := 42;
  LMsg := CaptureConversionError(
    procedure
    begin
      TNullableRtti.SetInstanceValue(TypeInfo(TNullable<Integer>), @N, TValue.From<TRttiBytes>(LEmptyBytes));
    end);
  Assert.IsTrue(LMsg.Contains('TRttiBytes'), 'the rejected source type must be named; got: ' + LMsg);
  Assert.IsTrue(N.HasValue, 'a refused empty-source write must not clear the destination');
  Assert.AreEqual(42, N.Value, 'a refused empty-source write must not overwrite the destination');
end;

procedure TNullableRttiTests.JsonRejectsNonFiniteFloatsOnEncode;

  procedure AssertRefused(ATypeInfo: PTypeInfo; const AValue: TValue; const AWhat: string);
  var
    LMsg: string;
  begin
    LMsg := CaptureConversionError(
      procedure
      begin
        TNullableRtti.ValueToJSON(ATypeInfo, AValue).Free;
      end);
    Assert.IsTrue(LMsg.Contains(GetTypeName(ATypeInfo)), AWhat + ': the message must name the type; got: ' + LMsg);
  end;

begin
  { These used to emit the bare tokens NAN and INF, which are not JSON at all -- no
    conforming parser reads them back, so the value was unrecoverable rather than merely
    imprecise. Asserting the exception rather than the output on purpose: there is no
    correct token to compare against. }
  AssertRefused(TypeInfo(Double), TValue.From<Double>(NaN), 'Double NaN');
  AssertRefused(TypeInfo(Double), TValue.From<Double>(Infinity), 'Double +Inf');
  AssertRefused(TypeInfo(Double), TValue.From<Double>(NegInfinity), 'Double -Inf');
  AssertRefused(TypeInfo(Single), TValue.From<Single>(NaN), 'Single NaN');
  AssertRefused(TypeInfo(TDateTime), TValue.From<TDateTime>(NaN), 'TDateTime NaN');

  { Finite values of the same types must be unaffected, or the guard is too wide. }
  Assert.IsFalse(CaptureJson(TypeInfo(Double), TValue.From<Double>(1.5)).IsEmpty, 'a finite Double must still encode');
  Assert.IsFalse(CaptureJson(TypeInfo(Single), TValue.From<Single>(1.5)).IsEmpty, 'a finite Single must still encode');
end;

procedure TNullableRttiTests.JsonFloatDecodeRangeChecksAndRejectsNonFinite;
var
  LNum: TJSONNumber;
  LStr: TJSONString;
begin
  { 1e39 exceeds Single but not Double, so the old code parsed it happily and left the
    narrowing to the caller's unbox: EOverflow leaked on 10.4/11, and 12/13 stored +Inf,
    a value the wire never contained. }
  LNum := TJSONNumber.Create('1e39');
  try
    Assert.IsTrue(CaptureConversionError(
      procedure
      begin
        TNullableRtti.FromJSON<Single>(LNum);
      end).Contains('Single'), 'FromJSON<Single> must reject an out-of-range float by name');

    Assert.IsTrue(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Single), LNum);
      end).Contains('Single'), 'the runtime JSONToValue path must reject it too');

    // The same token is perfectly valid for a Double, and must still decode.
    Assert.AreEqual(Extended(1e39), Extended(TNullableRtti.JSONToValue(TypeInfo(Double), LNum).AsExtended), Extended(1e24),
      'a Double must still accept 1e39');
  finally
    LNum.Free;
  end;

  // Just inside Single's range must still work, or the bound is wrong.
  LNum := TJSONNumber.Create('3.4e38');
  try
    Assert.IsTrue(TNullableRtti.FromJSON<Single>(LNum).HasValue, 'an in-range Single must still decode');
  finally
    LNum.Free;
  end;

  { A non-finite value can only reach the decoder as a quoted string (the #7 tolerance) or
    via overflow. Refused for the same reason the encoder refuses to emit one. }
  LStr := TJSONString.Create('NaN');
  try
    Assert.IsTrue(CaptureConversionError(
      procedure
      begin
        TNullableRtti.JSONToValue(TypeInfo(Double), LStr);
      end).Contains('Double'), 'a non-finite quoted value must be rejected');
  finally
    LStr.Free;
  end;
end;

procedure TNullableRttiTests.JsonDoubleEmitsExactText;
var
  LJustAboveOne, LOne: Double;
  LExt, LExtBack: Extended;
  LExtText: string;
  LRoundTripped: Double;
  LNum: TJSONNumber;
begin
  { The defect: TJSONNumber.Create(Double) rendered fewer significant digits than the type
    carries, so the Double immediately above 1 came out as "1" and the value was gone.
    Asserting the emitted TEXT rather than a round trip, because the text is what this
    ticket is responsible for -- see the round-trip note below. }
  LJustAboveOne := 1.0000000000000002;
  LOne := 1.0;
  { Compared BITWISE. DUnitX's AreNotEqual for Double applies a tolerance, so it reported
    these two as equal and the guard passed vacuously -- measured, not assumed. The whole
    point of this test is a one-ulp difference, which no tolerance-based compare can see. }
  Assert.IsTrue(PUInt64(@LJustAboveOne)^ <> PUInt64(@LOne)^,
    'the operand must really differ from 1.0 bitwise, or this test proves nothing');
  Assert.AreEqual('1.0000000000000002', CaptureJson(TypeInfo(Double), TValue.From<Double>(LJustAboveOne)),
    'the Double above 1.0 must emit all the digits it needs');

  { Shortest-sufficient, not always-maximum: ordinary values must stay readable rather
    than becoming 0.10000000000000001. }
  Assert.AreEqual('0.1', CaptureJson(TypeInfo(Double), TValue.From<Double>(0.1)), '0.1 must stay 0.1');
  Assert.AreEqual('1', CaptureJson(TypeInfo(Double), TValue.From<Double>(1.0)), '1.0 must stay 1');
  Assert.AreEqual('-2.5', CaptureJson(TypeInfo(Double), TValue.From<Double>(-2.5)), '-2.5 must stay -2.5');

  { Extended is encoded at DOUBLE precision by documented decision, not exactly -- the RTL
    formatter cannot render more, so promising otherwise would mean silently emitting "1"
    for a value that is not 1. Asserted at that precision, which is the actual contract.
    Pinned here so the limit is deliberate rather than rediscovered as a bug. }
  LExt := 1.0;
  LExt := LExt + 1e-18;
  LExtText := CaptureJson(TypeInfo(Extended), TValue.From<Extended>(LExt));
  Assert.IsTrue(TryStrToFloat(LExtText, LExtBack, TFormatSettings.Invariant),
    'an Extended must emit parseable text; got: ' + LExtText);
  Assert.IsTrue(Double(LExtBack) = Double(LExt),
    'an Extended must round-trip to Double precision, which is what is promised');

  { End-to-end exactness, which needs a sound DECODER as well as this encoder. This block
    used to be excluded on 10.4 Sydney, where TJSONNumber.Value normalised the token back
    to "1" regardless of what was emitted; that was #25, now fixed by reading the node
    through ToJSON, so the guard is gone and every supported version runs it. }
  LNum := TJSONNumber.Create('1.0000000000000002');
  try
    LRoundTripped := TNullableRtti.FromJSON<Double>(LNum).Value;
  finally
    LNum.Free;  // FromJSON does not take ownership (I-10)
  end;
  Assert.IsTrue(PUInt64(@LJustAboveOne)^ = PUInt64(@LRoundTripped)^,
    'the Double above 1.0 must survive the round trip bit-for-bit');
end;

initialization
  TDUnitX.RegisterTestFixture(TNullableRttiTests);

end.
