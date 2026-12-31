unit radNullable.Rtti;
(*
  TNullable<T> for Delphi 10.4 and higher

  https://github.com/radprogrammer/radNullableTypes

  License: MIT
  Copyright (c) 2026 Darian Miller


  radNullable.Rtti
  ---------------------
  Variant, TValue and JSON conversions for TNullable<T>.

  This lives apart from radNullable so that merely declaring a nullable
  field does not drag System.Rtti, System.Variants and System.JSON into the
  unit doing the declaring.

  Two layers:

    * Compile-time helpers (ToVariant<T>, ToJSON<T>, ...) for call sites that
      know T.

    * Runtime helpers (IsNullable, TryGetInstanceValue, MakeNullable, ...) for
      an RTTI-driven serializer walking an object's fields, which encounters
      TNullable<Integer> only as a PTypeInfo and has no compile-time T.

  DEPENDENCY ON THE CORE UNIT: the runtime layer reads the private FValue and
  FHasValue fields through RTTI. That only works because radNullable
  declares {$RTTI EXPLICIT FIELDS([vcPrivate, ...])}. If that directive is ever
  removed or narrowed, Inspect will stop recognising nullables and every
  IsNullable call will quietly return False.

  ABSENT vs NULL: ToJSON returns TJSONNull for a null nullable. A serializer
  that needs to distinguish "omit the property" from "emit null" -- JSON Merge
  Patch, and the PATCH endpoints of most cloud providers -- must test HasValue
  itself and skip the property. A two-state nullable cannot express that
  difference on its own.

  OWNERSHIP: every function returning TJSONValue returns a newly allocated
  instance owned by the caller. Functions accepting TJSONValue do not take
  ownership.

  USING THIS FROM A FULL SERIALIZER: a serializer that has its own value encoder
  (and its own attributes -- custom enum wire names, numeric/date policies, etc.)
  should consume only the PRESENCE + EXTRACTION helpers and encode the inner value
  itself: IsNullable / IsTriState to recognise the field, Presence / InstanceHasValue
  for the state, GetValueType / GetTriStateValueType for the inner T (read enum-name
  attributes off that type), and TryGetInstanceValue / TryGetTriStateValue to pull the
  inner TValue -- then write it with its own encoder. It should NOT route the whole
  field through ToJSON / ToVariant / TriStateToJSON: those bake in THIS unit's scalar
  encoding (GetEnumName for enums, ISO 8601 for dates), which silently bypasses the
  serializer's own attribute handling. The ToJSON / TriStateToJSON convenience encoders
  are a self-contained fallback for callers that have no serializer of their own. This
  is why enum wire-name mapping deliberately does not live here (issue #10): it belongs
  in the serializer, e.g. radJSON's [JsonEnumNames].
*)

interface

uses
  System.TypInfo,
  System.Rtti,
  System.Variants,
  System.JSON,
  System.SyncObjs,
  System.Generics.Collections,
  radNullable;

type
  ENullableConversion = class(ENullable);

  /// <summary>
  ///   Cached description of a closed TNullable&lt;T&gt; instantiation.
  ///   ValueType is nil when the inspected type is not a nullable.
  /// </summary>
  TNullableTypeInfo = record
  private
    FValueType: PTypeInfo;
    FValueField: TRttiField;
    FHasValueField: TRttiField;
  public
    function IsNullable: Boolean; inline;
    property ValueType: PTypeInfo read FValueType;
    property ValueField: TRttiField read FValueField;
    property HasValueField: TRttiField read FHasValueField;
  end;

  /// <summary>The three states of a TTriState&lt;T&gt; instance.</summary>
  TTriStatePresence = (tspUnset, tspNull, tspValue);

  /// <summary>
  ///   Cached description of a closed TTriState&lt;T&gt; instantiation.
  ///   IsTriState is False when the inspected type is not a tri-state.
  /// </summary>
  TTriStateTypeInfo = record
  private
    FValueType: PTypeInfo;     // the inner T
    FNullableType: PTypeInfo;  // the nested TNullable<T> type
    FNullableField: TRttiField;
    FIsSetField: TRttiField;
  public
    function IsTriState: Boolean; inline;
    property ValueType: PTypeInfo read FValueType;
    property NullableType: PTypeInfo read FNullableType;
    property NullableField: TRttiField read FNullableField;
    property IsSetField: TRttiField read FIsSetField;
  end;

  TNullableRtti = class sealed
  private
    class var FContext: TRttiContext;
    class var FCache: TDictionary<PTypeInfo, TNullableTypeInfo>;
    class var FTriCache: TDictionary<PTypeInfo, TTriStateTypeInfo>;
    class var FLock: TCriticalSection;
    class var FDateTimesAreUTC: Boolean;
    class constructor CreateClass;
    class destructor DestroyClass;
    class function CheckNullable(ATypeInfo: PTypeInfo): TNullableTypeInfo; static;
    class function CheckTriState(ATypeInfo: PTypeInfo): TTriStateTypeInfo; static;
    class function TypeNameOf(ATypeInfo: PTypeInfo): string; static;
    class function IsBooleanType(ATypeInfo: PTypeInfo): Boolean; static;
    class function IsUnsigned64(ATypeInfo: PTypeInfo): Boolean; static;
    class function DeclaredIntegerBounds(ATypeInfo: PTypeInfo; out ALow, AHigh: Int64; out AIsUInt64: Boolean): Boolean; static;
    class function TryCheckedCast(const AValue: TValue; ATargetType: PTypeInfo; out AResult: TValue; out ARangeError: string): Boolean; static;
    class function TryCheckedAs<T>(const AValue: TValue; out AResult: T; out ARangeError: string): Boolean; static;
    class function TryVariantTo<T>(const AValue: Variant; out ANullable: TNullable<T>; out ARangeError: string): Boolean; static;
    class function NumericText(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): string; static;
    class function StringText(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): string; static;
    class function BooleanOf(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): Boolean; static;
    class function ScalarText(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): string; static;
    class function BooleanOrdinal(ATypeInfo: PTypeInfo; AValue: Boolean): Int64; static;
    class function FloatTypeOf(ATypeInfo: PTypeInfo): TFloatType; static;
    class function NestedNullable(const AInfo: TTriStateTypeInfo; AInstance: Pointer): Pointer; static;
    class function FloatToJSONText(const AValue: Extended; AFloatType: TFloatType): string; static;
  public
    /// <summary>
    ///   Describes a type, returning a record whose IsNullable is False when
    ///   ATypeInfo is not a TNullable&lt;T&gt;. Results are cached per
    ///   PTypeInfo; the cached TRttiField references stay valid because this
    ///   class holds a TRttiContext open for its lifetime.
    /// </summary>
    class function Inspect(ATypeInfo: PTypeInfo): TNullableTypeInfo; static;

    { ---------------------------------------------------------------------
      Compile-time layer
      --------------------------------------------------------------------- }

    /// <summary>Returns Variants.Null when null, otherwise the wrapped value.</summary>
    class function ToVariant<T>(const ANullable: TNullable<T>): Variant; static;

    /// <summary>
    ///   Null, Unassigned and cleared Variants all map to a null nullable.
    ///   Raises ENullableConversion when the Variant holds something that
    ///   cannot become a T.
    /// </summary>
    class function FromVariant<T>(const AValue: Variant): TNullable<T>; static;

    /// <summary>Non-raising counterpart of FromVariant.</summary>
    class function TryFromVariant<T>(const AValue: Variant; out ANullable: TNullable<T>): Boolean; static;

    /// <summary>
    ///   Returns TValue.Empty when null, otherwise a TValue holding the
    ///   underlying T. Note this is the *inner* value; to box the record
    ///   itself use TValue.From&lt;TNullable&lt;T&gt;&gt; directly.
    /// </summary>
    class function ToValue<T>(const ANullable: TNullable<T>): TValue; static;

    /// <summary>
    ///   The UNTYPED TValue.Empty produces a null nullable. A TYPED value is stored even
    ///   when its contents are empty -- a nil dynamic array, a nil object reference, a nil
    ///   interface and an empty string all come back with HasValue set (I-15, #32).
    /// </summary>
    class function FromValue<T>(const AValue: TValue): TNullable<T>; static;

    /// <summary>Returns a TJSONNull when null. Caller owns the result.</summary>
    class function ToJSON<T>(const ANullable: TNullable<T>): TJSONValue; static;

    /// <summary>nil and TJSONNull both produce a null nullable.</summary>
    class function FromJSON<T>(const AJSON: TJSONValue): TNullable<T>; static;

    /// <summary>
    ///   Human-readable rendering; returns ANullText when null. Date and time
    ///   types render as ISO 8601, everything else via TValue.ToString.
    /// </summary>
    class function AsString<T>(const ANullable: TNullable<T>; const ANullText: string = ''): string; static;

    { ---------------------------------------------------------------------
      Runtime layer -- AInstance is a pointer to the TNullable<T> record itself,
      e.g. TRttiField.GetValue(...).GetReferenceToRawData, or the address of a
      field within an object.
      --------------------------------------------------------------------- }

    class function IsNullable(ATypeInfo: PTypeInfo): Boolean; static;

    /// <summary>The T of a TNullable&lt;T&gt;, or nil if not a nullable.</summary>
    class function GetValueType(ATypeInfo: PTypeInfo): PTypeInfo; static;

    class function InstanceHasValue(ATypeInfo: PTypeInfo; AInstance: Pointer): Boolean; static;

    class function TryGetInstanceValue(ATypeInfo: PTypeInfo; AInstance: Pointer; out AValue: TValue): Boolean; static;

    /// <summary>
    ///   Writes AValue and marks the instance as having a value. AValue is
    ///   cast to the underlying type when it does not already match, so an
    ///   Int64 from a JSON parser can be stored into a TNullable&lt;Integer&gt;.
    ///   The UNTYPED TValue.Empty sets the instance to null (releasing any stored
    ///   value) rather than storing Default(T), matching FromValue&lt;T&gt;. A TYPED
    ///   value whose contents are empty is STORED, with HasValue set (I-15, #32).
    ///   An out-of-range or unconvertible AValue raises before any field is written,
    ///   so a rejected call leaves the destination exactly as it was.
    /// </summary>
    class procedure SetInstanceValue(ATypeInfo: PTypeInfo; AInstance: Pointer; const AValue: TValue); static;

    class procedure SetInstanceNull(ATypeInfo: PTypeInfo; AInstance: Pointer); static;

    /// <summary>
    ///   Boxes a null TNullable&lt;T&gt; given only its PTypeInfo. The record
    ///   is zero-filled rather than constructed, which is exactly the null
    ///   state; the Initialize operator is not invoked and does not need to be.
    /// </summary>
    class function MakeNull(ATypeInfo: PTypeInfo): TValue; static;

    /// <summary>Boxes a TNullable&lt;T&gt; holding AValue.</summary>
    class function MakeNullable(ATypeInfo: PTypeInfo; const AValue: TValue): TValue; static;

    /// <summary>
    ///   Converts a plain (non-nullable) value to JSON. Exposed because a
    ///   serializer that has unwrapped a nullable still needs to encode the
    ///   inner value. Caller owns the result.
    /// </summary>
    class function ValueToJSON(ATypeInfo: PTypeInfo; const AValue: TValue): TJSONValue; static;

    class function JSONToValue(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): TValue; static;

    { ---------------------------------------------------------------------
      Tri-state runtime layer -- for an RTTI-driven serializer walking a
      TTriState<T> field. AInstance is a pointer to the TTriState<T> record.
      These compose the nullable helpers above on the nested TNullable field.
      --------------------------------------------------------------------- }

    /// <summary>
    ///   Describes a type, returning a record whose IsTriState is False when
    ///   ATypeInfo is not a TTriState&lt;T&gt;. Cached like Inspect.
    /// </summary>
    class function InspectTriState(ATypeInfo: PTypeInfo): TTriStateTypeInfo; static;

    class function IsTriState(ATypeInfo: PTypeInfo): Boolean; static;

    /// <summary>The T of a TTriState&lt;T&gt;, or nil if not a tri-state.</summary>
    class function GetTriStateValueType(ATypeInfo: PTypeInfo): PTypeInfo; static;

    /// <summary>Reads which of the three states an instance is in.</summary>
    class function Presence(ATypeInfo: PTypeInfo; AInstance: Pointer): TTriStatePresence; static;

    /// <summary>Returns the inner value; True only in the Value state.</summary>
    class function TryGetTriStateValue(ATypeInfo: PTypeInfo; AInstance: Pointer; out AValue: TValue): Boolean; static;

    class procedure SetTriStateUnset(ATypeInfo: PTypeInfo; AInstance: Pointer); static;
    class procedure SetTriStateNull(ATypeInfo: PTypeInfo; AInstance: Pointer); static;

    /// <summary>Moves the instance to the Value state, casting AValue if needed.</summary>
    class procedure SetTriStateValue(ATypeInfo: PTypeInfo; AInstance: Pointer; const AValue: TValue); static;

    /// <summary>
    ///   Serializer convenience. Returns False when the field is Unset (the
    ///   caller must OMIT the property). When True, AJSON is the value to emit --
    ///   TJSONNull for Null, the encoded value for Value -- and the caller owns it.
    /// </summary>
    class function TriStateToJSON(ATypeInfo: PTypeInfo; AInstance: Pointer; out AJSON: TJSONValue): Boolean; static;

    /// <summary>
    ///   Deserializer convenience. nil (property absent) -&gt; Unset; TJSONNull -&gt;
    ///   Null; anything else -&gt; Value (decoded). Does not take ownership of AJSON.
    /// </summary>
    class procedure TriStateFromJSON(ATypeInfo: PTypeInfo; AInstance: Pointer; const AJSON: TJSONValue); static;

    /// <summary>
    ///   Controls TDateTime encoding. True (the default) treats stored
    ///   TDateTime values as already being UTC and emits them with a trailing
    ///   Z. Set to False if your TDateTime fields hold local time and you want
    ///   them converted on the way out. Most cloud APIs expect UTC.
    ///   <para>
    ///   Affects the TDateTime path ONLY. TDate and TTime are encoded with
    ///   FormatDateTime and decoded with TryStrToDate / TryStrToTime, none of
    ///   which consult a time zone, so the toggle cannot change their output --
    ///   there is nothing to test on those two and no test asserts otherwise.
    ///   </para>
    ///   <para>
    ///   True round-trips every value exactly, because no time-zone conversion
    ///   is involved. False does NOT, and the exception is not arithmetic drift:
    ///   a wall-clock time inside the daylight-saving GAP does not exist locally,
    ///   so encoding it raises ENullableConversion rather than inventing an
    ///   instant (#47). A time in the AMBIGUOUS fall-back hour does round-trip
    ///   exactly, because the emitted offset names which of the two occurrences
    ///   was meant -- the standard-time one, since GetUTCOffset is called without
    ///   ForceDaylight.
    ///   </para>
    /// </summary>
    class property DateTimesAreUTC: Boolean read FDateTimesAreUTC write FDateTimesAreUTC;
  end;


implementation
uses
  System.SysUtils,
  System.DateUtils,
  { IsNan / IsInfinite / MaxSingle for the float encode and decode guards (#30). }
  System.Math;

{ TNullableTypeInfo }

function TNullableTypeInfo.IsNullable: Boolean;
begin
  Result := FValueType <> nil;
end;

{ TTriStateTypeInfo }

function TTriStateTypeInfo.IsTriState: Boolean;
begin
  Result := FValueType <> nil;
end;

{ TNullableRtti }

class constructor TNullableRtti.CreateClass;
begin
  FContext := TRttiContext.Create;
  FContext.KeepContext; // keep the RTTI pool alive so cached TRttiFields stay valid
  FCache := TDictionary<PTypeInfo, TNullableTypeInfo>.Create;
  FTriCache := TDictionary<PTypeInfo, TTriStateTypeInfo>.Create;
  FLock := TCriticalSection.Create;
  FDateTimesAreUTC := True;
end;

class destructor TNullableRtti.DestroyClass;
begin
  FreeAndNil(FLock);
  FreeAndNil(FCache);
  FreeAndNil(FTriCache);
  FContext.DropContext;
  FContext.Free;
end;


class function TNullableRtti.Inspect(ATypeInfo: PTypeInfo): TNullableTypeInfo;
var
  LType: TRttiType;
  LValueField, LHasValueField: TRttiField;
begin
  Result := default(TNullableTypeInfo);
  if ATypeInfo = nil then
    Exit;

  FLock.Enter;
  try
    if FCache.TryGetValue(ATypeInfo, Result) then
      Exit;
  finally
    FLock.Leave;
  end;

  { A TNullable<T> is always a MANAGED record (it declares the Initialize operator
    required since 10.4, see design-invariant I-1), so its TTypeKind is tkMRecord,
    not tkRecord. Accept both: a hypothetical non-managed nullable would still be
    tkRecord, and gating on tkRecord alone silently rejects every real nullable. }
  if ATypeInfo^.Kind in [tkRecord, tkMRecord] then
  begin
    LType := FContext.GetType(ATypeInfo);
    { Name check plus shape check. Either alone would be too loose: another
      record could happen to have FValue/FHasValue fields, and a descendant
      naming scheme could change. }
    if (LType <> nil) and LType.Name.StartsWith('TNullable<') then
    begin
      LValueField := LType.GetField('FValue');
      LHasValueField := LType.GetField('FHasValue');
      if (LValueField <> nil) and (LValueField.FieldType <> nil) and
        (LHasValueField <> nil) and (LHasValueField.FieldType <> nil) and
        (LHasValueField.FieldType.Handle = System.TypeInfo(Boolean)) then
      begin
        Result.FValueType := LValueField.FieldType.Handle;
        Result.FValueField := LValueField;
        Result.FHasValueField := LHasValueField;
      end;
    end;
  end;

  { Benign race: two threads can both miss the cache above and compute the same
    ATypeInfo concurrently. The result is idempotent -- GetField returns the same
    TRttiField pointers from the shared kept-open FContext -- so this overwrite
    stores identical data either way. Worst case is one wasted recompute. }
  FLock.Enter;
  try
    FCache.AddOrSetValue(ATypeInfo, Result);
  finally
    FLock.Leave;
  end;
end;


class function TNullableRtti.CheckNullable(ATypeInfo: PTypeInfo): TNullableTypeInfo;
begin
  Result := Inspect(ATypeInfo);
  if not Result.IsNullable then
    raise ENullableConversion.CreateFmt('%s is not a TNullable<T>', [TypeNameOf(ATypeInfo)]);
end;


class function TNullableRtti.InspectTriState(ATypeInfo: PTypeInfo): TTriStateTypeInfo;
var
  LType: TRttiType;
  LNullableField, LIsSetField: TRttiField;
  LNullableInfo: TNullableTypeInfo;
begin
  Result := default(TTriStateTypeInfo);
  if ATypeInfo = nil then
    Exit;

  FLock.Enter;
  try
    if FTriCache.TryGetValue(ATypeInfo, Result) then
      Exit;
  finally
    FLock.Leave;
  end;

  { Like TNullable, TTriState declares Initialize and is therefore a managed
    record (tkMRecord), not tkRecord -- accept both. Name check plus shape check:
    the FNullable field must itself be a recognised TNullable, and FIsSet a
    Boolean. Requiring the nested nullable keeps a foreign look-alike out. }
  if ATypeInfo^.Kind in [tkRecord, tkMRecord] then
  begin
    LType := FContext.GetType(ATypeInfo);
    if (LType <> nil) and LType.Name.StartsWith('TTriState<') then
    begin
      LNullableField := LType.GetField('FNullable');
      LIsSetField := LType.GetField('FIsSet');
      if (LNullableField <> nil) and (LNullableField.FieldType <> nil) and
        (LIsSetField <> nil) and (LIsSetField.FieldType <> nil) and
        (LIsSetField.FieldType.Handle = System.TypeInfo(Boolean)) then
      begin
        LNullableInfo := Inspect(LNullableField.FieldType.Handle);
        if LNullableInfo.IsNullable then
        begin
          Result.FNullableType := LNullableField.FieldType.Handle;
          Result.FValueType := LNullableInfo.ValueType;
          Result.FNullableField := LNullableField;
          Result.FIsSetField := LIsSetField;
        end;
      end;
    end;
  end;

  FLock.Enter;
  try
    FTriCache.AddOrSetValue(ATypeInfo, Result);
  finally
    FLock.Leave;
  end;
end;


class function TNullableRtti.CheckTriState(ATypeInfo: PTypeInfo): TTriStateTypeInfo;
begin
  Result := InspectTriState(ATypeInfo);
  if not Result.IsTriState then
    raise ENullableConversion.CreateFmt('%s is not a TTriState<T>', [TypeNameOf(ATypeInfo)]);
end;


class function TNullableRtti.IsTriState(ATypeInfo: PTypeInfo): Boolean;
begin
  Result := InspectTriState(ATypeInfo).IsTriState;
end;


class function TNullableRtti.GetTriStateValueType(ATypeInfo: PTypeInfo): PTypeInfo;
begin
  Result := InspectTriState(ATypeInfo).ValueType;
end;


class function TNullableRtti.Presence(ATypeInfo: PTypeInfo; AInstance: Pointer): TTriStatePresence;
var
  LInfo: TTriStateTypeInfo;
  LNullable: TValue;
begin
  LInfo := CheckTriState(ATypeInfo);
  if not LInfo.FIsSetField.GetValue(AInstance).AsBoolean then
    Exit(tspUnset);
  { Present: consult the nested nullable (a copy is fine for reading). }
  LNullable := LInfo.FNullableField.GetValue(AInstance);
  if InstanceHasValue(LInfo.FNullableType, LNullable.GetReferenceToRawData) then
    Result := tspValue
  else
    Result := tspNull;
end;


class function TNullableRtti.TryGetTriStateValue(ATypeInfo: PTypeInfo; AInstance: Pointer; out AValue: TValue): Boolean;
var
  LInfo: TTriStateTypeInfo;
  LNullable: TValue;
begin
  LInfo := CheckTriState(ATypeInfo);
  AValue := TValue.Empty;
  if not LInfo.FIsSetField.GetValue(AInstance).AsBoolean then
    Exit(False);
  LNullable := LInfo.FNullableField.GetValue(AInstance);
  Result := TryGetInstanceValue(LInfo.FNullableType, LNullable.GetReferenceToRawData, AValue);
end;


class function TNullableRtti.NestedNullable(const AInfo: TTriStateTypeInfo; AInstance: Pointer): Pointer;
begin
  { The address OF the nested TNullable<T>, so the two-state writers can act on it in
    place. The writers used to replace the whole nested record via TRttiField.SetValue,
    which on 10.4 and 11 byte-copies a tkMRecord destination instead of treating it as
    managed -- so whatever the field held was never released (#24). Every reference
    accumulated: five replacements released none of the five.

    Note the READERS (Presence, TryGetTriStateValue) deliberately keep using
    FNullableField.GetValue(...).GetReferenceToRawData, which hands back a COPY. That is
    correct for reading and must not be switched to this: writing through a copy would
    update the copy and silently drop the write. }
  Result := PByte(AInstance) + AInfo.FNullableField.Offset;
end;

class procedure TNullableRtti.SetTriStateUnset(ATypeInfo: PTypeInfo; AInstance: Pointer);
var
  LInfo: TTriStateTypeInfo;
begin
  LInfo := CheckTriState(ATypeInfo);
  { Clear the nested nullable IN PLACE, so a managed value is released rather than pinned
    behind an absent field (I-7). In place, not by replacing the record -- see
    NestedNullable for why that matters on 10.4 and 11. }
  SetInstanceNull(LInfo.FNullableType, NestedNullable(LInfo, AInstance));
  LInfo.FIsSetField.SetValue(AInstance, TValue.From<Boolean>(False));
end;


class procedure TNullableRtti.SetTriStateNull(ATypeInfo: PTypeInfo; AInstance: Pointer);
var
  LInfo: TTriStateTypeInfo;
begin
  LInfo := CheckTriState(ATypeInfo);
  SetInstanceNull(LInfo.FNullableType, NestedNullable(LInfo, AInstance));
  LInfo.FIsSetField.SetValue(AInstance, TValue.From<Boolean>(True));
end;


class procedure TNullableRtti.SetTriStateValue(ATypeInfo: PTypeInfo; AInstance: Pointer; const AValue: TValue);
var
  LInfo: TTriStateTypeInfo;
begin
  LInfo := CheckTriState(ATypeInfo);
  { SetInstanceValue casts AValue to the underlying type when needed, and maps an EMPTY
    TValue to null exactly as MakeNullable's own guard used to (I-15) -- so the Null state
    is still what an empty value produces here.

    FIsSet is written only AFTER this returns: SetInstanceValue raises for a value that
    cannot be stored, and the record must not be left claiming presence over contents that
    were never written. }
  SetInstanceValue(LInfo.FNullableType, NestedNullable(LInfo, AInstance), AValue);
  LInfo.FIsSetField.SetValue(AInstance, TValue.From<Boolean>(True));
end;


class function TNullableRtti.TriStateToJSON(ATypeInfo: PTypeInfo; AInstance: Pointer; out AJSON: TJSONValue): Boolean;
var
  LInfo: TTriStateTypeInfo;
  LValue: TValue;
begin
  LInfo := CheckTriState(ATypeInfo);
  AJSON := nil;
  case Presence(ATypeInfo, AInstance) of
    tspUnset:
      Exit(False); // caller omits the property
    tspNull:
      AJSON := TJSONNull.Create;
    tspValue:
      begin
        TryGetTriStateValue(ATypeInfo, AInstance, LValue);
        AJSON := ValueToJSON(LInfo.ValueType, LValue);
      end;
    else
      { Unreachable: TTriStatePresence has exactly the three states handled above.
        Kept as a guard against a fourth state being added without updating this
        case, and typed ENullableConversion so the unit never raises a foreign
        exception class (the #7 error contract). }
      raise ENullableConversion.Create('TNullableRtti has unhandled Presence type');
  end;
  Result := True;
end;


class procedure TNullableRtti.TriStateFromJSON(ATypeInfo: PTypeInfo; AInstance: Pointer; const AJSON: TJSONValue);
var
  LInfo: TTriStateTypeInfo;
begin
  LInfo := CheckTriState(ATypeInfo);
  if AJSON = nil then
    SetTriStateUnset(ATypeInfo, AInstance)
  else if AJSON is TJSONNull then
    SetTriStateNull(ATypeInfo, AInstance)
  else
    SetTriStateValue(ATypeInfo, AInstance, JSONToValue(LInfo.ValueType, AJSON));
end;


class function TNullableRtti.TypeNameOf(ATypeInfo: PTypeInfo): string;
begin
  { TypeInfo() is an intrinsic declared as returning an untyped Pointer, not a
    PTypeInfo, so TypeInfo(T)^.Name does not compile (E2671). Route callers
    through here: the untyped Pointer binds to the PTypeInfo parameter, and
    GetTypeName handles the TSymbolName-to-string conversion. Also tolerates
    nil, which TValue.TypeInfo returns for an empty TValue. }
  if ATypeInfo = nil then
    Result := '<no type info>'
  else
    Result := GetTypeName(ATypeInfo);
end;


class function TNullableRtti.IsBooleanType(ATypeInfo: PTypeInfo): Boolean;
begin
  Result := (ATypeInfo = System.TypeInfo(Boolean)) or
    (ATypeInfo = System.TypeInfo(ByteBool)) or
    (ATypeInfo = System.TypeInfo(WordBool)) or
    (ATypeInfo = System.TypeInfo(LongBool));
end;


class function TNullableRtti.IsUnsigned64(ATypeInfo: PTypeInfo): Boolean;
var
  LData: PTypeData;
begin
  { UInt64 is the one tkInt64 type whose declared bounds come back inverted. }
  LData := GetTypeData(ATypeInfo);
  Result := LData^.MinInt64Value > LData^.MaxInt64Value;
end;


class function TNullableRtti.DeclaredIntegerBounds(ATypeInfo: PTypeInfo; out ALow, AHigh: Int64; out AIsUInt64: Boolean): Boolean;
var
  LData: PTypeData;
begin
  { THE ONE PLACE INTEGER BOUNDS ARE DECIDED (#26). Every write now reaches it through
    TryCheckedCast, so a limit cannot be right in one conversion path and wrong in
    another -- four partially overlapping guards is what that ticket was filed about.

    DECLARED bounds, not the storage width, which is the distinction #8 missed: it took
    the limits from OrdType alone, so a subrange such as 1..12 was checked against
    -128..127 and accepted 13. Returns False for every other kind; the caller then hands
    the value to the RTL unexamined, exactly as before. }
  ALow := 0;
  AHigh := 0;
  AIsUInt64 := False;
  if ATypeInfo = nil then
    Exit(False);

  LData := GetTypeData(ATypeInfo);
  case ATypeInfo^.Kind of
    tkInteger:
      begin
        { MinValue / MaxValue are typed Integer in TTypeData, so for the three unsigned
          OrdTypes they must be read back as Cardinal -- otherwise Cardinal's maximum
          arrives as -1 and every Cardinal looks out of range. That inversion is exactly
          why #8 avoided these fields; reinterpreting by OrdType is what makes them
          usable, and the declared Min comes along with it. }
        case LData^.OrdType of
          otSByte, otSWord, otSLong:
            begin
              ALow := LData^.MinValue;
              AHigh := LData^.MaxValue;
            end;
          otUByte, otUWord, otULong:
            begin
              ALow := Cardinal(LData^.MinValue);
              AHigh := Cardinal(LData^.MaxValue);
            end;
        else
          { An OrdType this unit does not know. Decide nothing rather than guess a
            limit -- a wrong bound here would reject values that are legal. }
          Exit(False);
        end;
        Result := True;
      end;

    tkInt64:
      begin
        { UInt64's declared maximum cannot be held in the signed field that reports it,
          which is why it comes back inverted (Min 0 > Max -1). Flagged rather than
          squeezed into AHigh: with the flag set, AHigh is High(Int64) and anything ABOVE
          it is accepted too, which is the only way to express the full range in Int64
          terms. A plain Int64 subrange reports honest bounds and needs nothing special --
          and it does have the same defect: measured, Int64(20000000000) casts into a
          declared 0..10000000000 and stores 20000000000. }
        AIsUInt64 := IsUnsigned64(ATypeInfo);
        if AIsUInt64 then
        begin
          ALow := 0;
          AHigh := High(Int64);
        end
        else
        begin
          ALow := LData^.MinInt64Value;
          AHigh := LData^.MaxInt64Value;
        end;
        Result := True;
      end;
  else
    Result := False;
  end;
end;


class function TNullableRtti.TryCheckedCast(const AValue: TValue; ATargetType: PTypeInfo; out AResult: TValue; out ARangeError: string): Boolean;
var
  LLow, LHigh, LSigned: Int64;
  LUnsigned: UInt64;
  LTargetIsUInt64, LSourceExceedsInt64, LFits: Boolean;
begin
  { The checked conversion every field write goes through. Returns False with ARangeError
    carrying a finished message when the value is outside the target's declared bounds,
    and False with ARangeError EMPTY when the RTL simply refuses the cast -- a caller that
    can reach both words the second itself, because each layer names a different target
    shape (TNullable<T>, the inner T). The two JSON callers reach only the first, since
    they build the source TValue themselves, and keep their own wording for it. }
  ARangeError := '';
  { LSigned is deliberately NOT pre-set -- both arms of the branch below assign it, and the
    compiler proves that (H2077 on an initializer here). LUnsigned and the two bounds are,
    because it cannot: each is read only on a path that also writes it. }
  LLow := 0;
  LHigh := 0;
  LUnsigned := 0;

  { A value already of the target type is stored unchanged -- the same short circuit
    TValue.TryCast makes internally. Deliberately placed BEFORE the range check: storing a
    T into a T is not a conversion, so a subrange variable that somehow already holds an
    out-of-declaration value must not start being rejected by this. }
  if (ATargetType <> nil) and (AValue.TypeInfo = ATargetType) then
  begin
    AResult := AValue;
    Exit(True);
  end;

  { ONLY an integer-family source landing in an integer-family target can wrap silently,
    which is why nothing else is examined. Measured on all four versions, both platforms:
    the RTL refuses tkInteger -> tkEnumeration, tkInteger -> tkChar and tkFloat -> tkInteger
    outright (Conversions[] holds ConvFail for those pairs), so there is no silent path to
    guard there -- and widening the check to tkEnumeration would be actively wrong, since
    LongBool declares the full Integer range while Boolean declares 0..1 and the extended
    Booleans store True as all-bits-set (#31). }
  if (AValue.TypeInfo <> nil) and (AValue.TypeInfo^.Kind in [tkInteger, tkInt64]) and
    DeclaredIntegerBounds(ATargetType, LLow, LHigh, LTargetIsUInt64) then
  begin
    { AsOrdinal honours the SOURCE OrdType, so a Cardinal above High(Integer) arrives as
      the positive value it is. For tkInt64 it returns the signed field instead, so an
      unsigned 64-bit source has to be read through AsUInt64 first or High(UInt64) would
      present itself as -1 and be rejected as negative. }
    if (AValue.TypeInfo^.Kind = tkInt64) and IsUnsigned64(AValue.TypeInfo) then
    begin
      LUnsigned := AValue.AsUInt64;
      LSourceExceedsInt64 := LUnsigned > UInt64(High(Int64));
      LSigned := Int64(LUnsigned);
    end
    else
    begin
      LSourceExceedsInt64 := False;
      LSigned := AValue.AsOrdinal;
    end;

    if LSourceExceedsInt64 then
      LFits := LTargetIsUInt64
    else
      LFits := (LSigned >= LLow) and (LSigned <= LHigh);

    if not LFits then
    begin
      AResult := TValue.Empty;
      if LSourceExceedsInt64 then
        ARangeError := Format('Value %s is out of range for %s', [UIntToStr(LUnsigned), TypeNameOf(ATargetType)])
      else
        ARangeError := Format('Value %d is out of range for %s', [LSigned, TypeNameOf(ATargetType)]);
      Exit(False);
    end;
  end;

  { EmptyAsAnyType = False, which the parameter does NOT default to. Left at its default,
    an IsEmpty source converts SUCCESSFULLY to a zeroed value of ANY target type -- so once
    #32 let a typed empty past the callers' guards, a nil TBytes or a nil object would have
    quietly satisfied a TNullable<Integer> as 0 instead of being refused. Nothing is lost by
    switching it off: every caller tests TypeInfo = nil itself before getting here, and a
    typed empty whose type genuinely matches the target still takes the identical-type short
    circuit above. }
  Result := AValue.TryCast(ATargetType, AResult, False);
end;


class function TNullableRtti.TryCheckedAs<T>(const AValue: TValue; out AResult: T; out ARangeError: string): Boolean;
var
  LCast: TValue;
begin
  { The compile-time layer's unbox, routed through the same TryCheckedCast the runtime
    layer uses so the bounds stay decided in one place. The second step cannot narrow
    again: a successful cast leaves LCast holding TypeInfo(T) exactly, so TryAsType<T>
    takes TryCast's identical-type short circuit. }
  Result := TryCheckedCast(AValue, System.TypeInfo(T), LCast, ARangeError);
  if Result then
    { EmptyAsAnyType = False here too, for the reason given in TryCheckedCast. }
    Result := LCast.TryAsType<T>(AResult, False);
end;


{ Compile-time layer }

class function TNullableRtti.ToVariant<T>(const ANullable: TNullable<T>): Variant;
begin
  if not ANullable.HasValue then
    Exit(System.Variants.Null);

  { No Variant type represents some T. Among the declared aliases that is TGUID alone --
    the other thirteen round-trip correctly, including the extended Booleans, which go via
    a Boolean Variant. The RTL raises for those, and I-14 says this unit must not leak it.

    DECISION (#28): the CAPABILITY is deliberately not added. The RTL has no GUID<->Variant
    conversion in either direction, so supporting it would mean encoding to a string here
    AND parsing one back in FromVariant -- a new feature on both sides rather than an
    error-contract fix, and one that would make this layer disagree with itself unless both
    halves landed together. TNullableGuid continues to work through JSON and TValue.

    Two classes, not a catch-all: TValue refuses the cast with EInvalidCast, and the
    Variant layer refuses it with the EVariantError family (EVariantTypeCastError descends
    from it). Anything else is an unrelated defect and must keep propagating. }
  try
    Result := TValue.From<T>(ANullable.Value).AsVariant;
  except
    on E: EInvalidCast do
      raise ENullableConversion.CreateFmt('Cannot convert TNullable<%s> to a Variant; no Variant type represents it', [TypeNameOf(System.TypeInfo(T))]);
    on E: EVariantError do
      raise ENullableConversion.CreateFmt('Cannot convert TNullable<%s> to a Variant; no Variant type represents it', [TypeNameOf(System.TypeInfo(T))]);
  end;
end;


class function TNullableRtti.FromVariant<T>(const AValue: Variant): TNullable<T>;
var
  LRangeError: string;
begin
  { Goes to the shared implementation rather than through TryFromVariant, only so the
    out-of-range reason survives. Saying "Cannot convert Variant of type Integer to
    TNullable<Byte>" for the value 256 names the wrong culprit -- the TYPE converts fine,
    the VALUE does not fit -- and that confusion is the thing #26 is about. }
  if not TryVariantTo<T>(AValue, Result, LRangeError) then
    if LRangeError <> '' then
      raise ENullableConversion.Create(LRangeError)
    else
      raise ENullableConversion.CreateFmt('Cannot convert Variant of type %s to TNullable<%s>', [VarTypeAsText(VarType(AValue)), TypeNameOf(System.TypeInfo(T))]);
end;


class function TNullableRtti.TryFromVariant<T>(const AValue: Variant; out ANullable: TNullable<T>): Boolean;
var
  LRangeError: string;
begin
  { A Try function reports False and says nothing, so the reason is discarded here. }
  Result := TryVariantTo<T>(AValue, ANullable, LRangeError);
end;


class function TNullableRtti.TryVariantTo<T>(const AValue: Variant; out ANullable: TNullable<T>; out ARangeError: string): Boolean;
var
  LValue: T;
begin
  ARangeError := '';
  if VarIsClear(AValue) or VarIsNull(AValue) or VarIsEmpty(AValue) then
  begin
    ANullable := TNullable<T>.Null;
    Exit(True);
  end;

  { TValue.FromVariant raises for a Variant it cannot box AT ALL -- a variant array is the
    plain case -- and it raises BEFORE TryAsType is reached, so the one call meant to make
    this safe was itself the leak (#28). A Try function that raises is the worst shape of
    this defect: the caller has explicitly asked not to be raised at.

    Only the EVariantError family is caught, which is exactly "this Variant cannot be
    converted" (EVariantTypeCastError descends from it). No catch-all: a bug elsewhere must
    still surface rather than being reported as an unconvertible Variant. Note an
    unconvertible SCALAR already behaved correctly -- TryAsType returns False for it -- so
    only the cannot-box-at-all path needed this.

    TryCheckedAs rather than TryAsType: a Variant holding 256 boxed into a TNullable<Byte>
    used to come back True with 0 stored, because the RTL reports a narrowing ordinal cast
    as a SUCCESS (#26). }
  try
    Result := TryCheckedAs<T>(TValue.FromVariant(AValue), LValue, ARangeError);
  except
    on E: EVariantError do
      Result := False;
  end;

  if Result then
    ANullable := TNullable<T>.Create(LValue)
  else
    ANullable := TNullable<T>.Null;
end;


class function TNullableRtti.ToValue<T>(const ANullable: TNullable<T>): TValue;
begin
  if ANullable.HasValue then
    Result := TValue.From<T>(ANullable.Value)
  else
    Result := TValue.Empty;
end;


class function TNullableRtti.FromValue<T>(const AValue: TValue): TNullable<T>;
var
  LValue: T;
  LRangeError: string;
begin
  { TypeInfo = nil, not IsEmpty: only an UNTYPED TValue means null (I-15). IsEmpty is also
    True for a nil dynamic array, a nil object and a nil interface, which are PRESENT
    values -- so a present empty TBytes used to come back null from its own round trip
    (#32). }
  if AValue.TypeInfo = nil then
    Exit(TNullable<T>.Null);
  { TryCheckedAs rather than AsType so a mismatch raises ENullableConversion instead of
    a bare EInvalidCast -- the same treatment FromVariant already gave this case -- and so
    a narrowing ordinal cast is refused rather than reported as a success. TryAsType alone
    stored the low bytes: an Integer 256 became a Byte 0 with HasValue set (#26). }
  if not TryCheckedAs<T>(AValue, LValue, LRangeError) then
    if LRangeError <> '' then
      raise ENullableConversion.Create(LRangeError)
    else
      raise ENullableConversion.CreateFmt('Cannot convert a %s to TNullable<%s>',
        [TypeNameOf(AValue.TypeInfo), TypeNameOf(System.TypeInfo(T))]);
  Result := TNullable<T>.Create(LValue);
end;


class function TNullableRtti.ToJSON<T>(const ANullable: TNullable<T>): TJSONValue;
begin
  if not ANullable.HasValue then
    Exit(TJSONNull.Create);
  Result := ValueToJSON(System.TypeInfo(T), TValue.From<T>(ANullable.Value));
end;


class function TNullableRtti.FromJSON<T>(const AJSON: TJSONValue): TNullable<T>;
var
  LValue: T;
  LRangeError: string;
begin
  if (AJSON = nil) or (AJSON is TJSONNull) then
    Exit(TNullable<T>.Null);
  { JSONToValue already raises ENullableConversion for a bad payload; this guards the
    final unbox, which would otherwise leak EInvalidCast when the decoded TValue
    cannot become T (e.g. a Double decode targeting a TNullable<Single>). Checked as well
    as guarded, for the same reason FromValue is: JSONToValue is handed TypeInfo(T), so
    for an integer T it has already range-checked and raised with the detail -- but nothing
    guarantees a future decode branch returns the exact T, and an unbox that narrows
    silently would undo the check immediately above it (#26). The range message is
    therefore discarded here: by the time this line decides anything, the informative
    version has already been raised from inside JSONToValue. }
  if not TryCheckedAs<T>(JSONToValue(System.TypeInfo(T), AJSON), LValue, LRangeError) then
    raise ENullableConversion.CreateFmt('Decoded JSON cannot be stored in TNullable<%s>',
      [TypeNameOf(System.TypeInfo(T))]);
  Result := TNullable<T>.Create(LValue);
end;


class function TNullableRtti.AsString<T>(const ANullable: TNullable<T>; const ANullText: string = ''): string;
var
  LInfo: PTypeInfo;
  LValue: TValue;
  LJSON: TJSONValue;
begin
  if not ANullable.HasValue then
    Exit(ANullText);

  LInfo := System.TypeInfo(T);
  LValue := TValue.From<T>(ANullable.Value);

  if (LInfo = System.TypeInfo(TDateTime)) or (LInfo = System.TypeInfo(TDate)) or
    (LInfo = System.TypeInfo(TTime)) then
  begin
    LJSON := ValueToJSON(LInfo, LValue);
    try
      Result := LJSON.Value;
    finally
      LJSON.Free;
    end;
    Exit;
  end;

  Result := LValue.ToString;
end;


{ Runtime layer }

class function TNullableRtti.IsNullable(ATypeInfo: PTypeInfo): Boolean;
begin
  Result := Inspect(ATypeInfo).IsNullable;
end;


class function TNullableRtti.GetValueType(ATypeInfo: PTypeInfo): PTypeInfo;
begin
  Result := Inspect(ATypeInfo).ValueType;
end;


class function TNullableRtti.InstanceHasValue(ATypeInfo: PTypeInfo; AInstance: Pointer): Boolean;
begin
  Result := CheckNullable(ATypeInfo).HasValueField.GetValue(AInstance).AsBoolean;
end;


class function TNullableRtti.TryGetInstanceValue(ATypeInfo: PTypeInfo; AInstance: Pointer; out AValue: TValue): Boolean;
var
  LInfo: TNullableTypeInfo;
begin
  LInfo := CheckNullable(ATypeInfo);
  Result := LInfo.HasValueField.GetValue(AInstance).AsBoolean;
  if Result then
    AValue := LInfo.ValueField.GetValue(AInstance)
  else
    AValue := TValue.Empty;
end;


class procedure TNullableRtti.SetInstanceValue(ATypeInfo: PTypeInfo; AInstance: Pointer; const AValue: TValue);
var
  LInfo: TNullableTypeInfo;
  LValue: TValue;
  LRangeError: string;
begin
  LInfo := CheckNullable(ATypeInfo);

  { An UNTYPED TValue carries nothing to store, so it means null -- the same mapping the
    compile-time FromValue<T> already documents. This must come BEFORE the cast below:
    TValue.Empty.TryCast into the inner type SUCCEEDS, yielding a default-constructed
    value, so without this guard the instance would report HasValue for a value that was
    never supplied.

    TypeInfo = nil rather than IsEmpty, which is the #32 decision recorded on I-15. IsEmpty
    is also True for a nil dynamic array, a nil object, a nil interface and the other nil
    reference kinds -- all PRESENT values -- so this guard used to turn a present empty
    TBytes into an absent one, and on the tri-state path into an explicit null, which on a
    PATCH surface means "clear this attribute". An empty STRING was never affected: IsEmpty
    answers by TypeKind and the string kinds fall through to False. }
  if AValue.TypeInfo = nil then
  begin
    SetInstanceNull(ATypeInfo, AInstance);
    Exit;
  end;

  { TryCheckedCast, not a bare TryCast: the RTL reports a narrowing ordinal cast as a
    SUCCESS while storing the low bytes, so an Int64 2147483648 arriving from a JSON
    parser landed in a TNullable<Integer> as -2147483648 with HasValue set -- a value the
    caller never supplied, and no exception to catch (#26). Both raises happen BEFORE any
    field write, which is what leaves a rejected destination exactly as it was. }
  if not TryCheckedCast(AValue, LInfo.ValueType, LValue, LRangeError) then
    if LRangeError <> '' then
      raise ENullableConversion.Create(LRangeError)
    else
      raise ENullableConversion.CreateFmt('Cannot store a %s into %s', [TypeNameOf(AValue.TypeInfo), TypeNameOf(ATypeInfo)]);

  LInfo.ValueField.SetValue(AInstance, LValue);
  LInfo.HasValueField.SetValue(AInstance, TValue.From<Boolean>(True));
end;


class procedure TNullableRtti.SetInstanceNull(ATypeInfo: PTypeInfo; AInstance: Pointer);
var
  LInfo: TNullableTypeInfo;
  LEmpty: TValue;
begin
  LInfo := CheckNullable(ATypeInfo);
  { Clear FValue as well as FHasValue so a managed T does not keep a string or
    interface alive behind a null. }
  TValue.Make(nil, LInfo.ValueType, LEmpty);
  LInfo.ValueField.SetValue(AInstance, LEmpty);
  LInfo.HasValueField.SetValue(AInstance, TValue.From<Boolean>(False));
end;


class function TNullableRtti.MakeNull(ATypeInfo: PTypeInfo): TValue;
begin
  CheckNullable(ATypeInfo);
  TValue.Make(nil, ATypeInfo, Result);
end;


class function TNullableRtti.MakeNullable(ATypeInfo: PTypeInfo; const AValue: TValue): TValue;
begin
  Result := MakeNull(ATypeInfo);
  { Still the same test SetInstanceValue makes, so the two agree: a typed empty value is
    BOXED AS A VALUE here, not skipped (#32). Redundant rather than load-bearing -- the
    callee would route an untyped TValue to SetInstanceNull and MakeNull has already
    produced a null -- and kept so the boxing path does not depend on the callee for its
    early-out (I-15). }
  if AValue.TypeInfo <> nil then
    SetInstanceValue(ATypeInfo, Result.GetReferenceToRawData, AValue);
end;


{ Scalar JSON mapping }

class function TNullableRtti.ValueToJSON(ATypeInfo: PTypeInfo; const AValue: TValue): TJSONValue;
var
  LFloatType: TFloatType;
begin
  if ATypeInfo = nil then
    raise ENullableConversion.Create('Cannot encode a value with no type information');

  { One guard at the boundary rather than a TryAsType at each of the eight accessors
    below. ValueToJSON reads the TValue through AsInt64 / AsExtended / AsCurrency /
    AsOrdinal / AsString / AsBoolean / AsUInt64 / AsType<TGUID> according to
    ATypeInfo, so a caller pairing a PTypeInfo with a TValue of another kind trips
    whichever one the branch selects. Translating here keeps every accessor -- and any
    added later -- inside the I-14 contract. Only the two foreign classes I-14 names
    are caught; an ENullableConversion raised inside the case passes straight through. }
  try
    case ATypeInfo^.Kind of
      tkInteger:
        { AsOrdinal, not AsInt64. AsInt64 special-cases Int64, UInt64 and Cardinal by exact
        type identity and falls through to AsInteger -- the signed long field -- for every
        OTHER tkInteger type, so a declared 0..3000000000 holding its maximum came out as
        -1294967296 (#44). AsOrdinal reads the value through the SOURCE's own OrdType and is
        exact for all six. Plain Cardinal was always right, which is what made this specific
        to a declared SUBRANGE whose maximum sits above High(Integer) -- and #26 had just
        taught the decoder to accept exactly those, so the two halves disagreed.

        THE KIND TEST IS LOAD-BEARING, NOT DEFENSIVE. AsOrdinal also accepts tkChar, tkWChar
        and tkEnumeration, which AsInt64 refuses, so calling it unconditionally would start
        encoding a Char, an enum or a Boolean paired with an integer PTypeInfo as a number
        instead of raising -- measured: every one of those raises today, and I-14 says they
        must keep doing so. Anything else is routed to AsInt64 so the EInvalidCast it raises
        reaches the single handler below, and so an EMPTY TValue keeps encoding as 0 exactly
        as it did before (see #32 for the standing question about empty-value semantics;
        this branch deliberately does not answer it). }
        if (AValue.TypeInfo <> nil) and (AValue.TypeInfo^.Kind in [tkInteger, tkInt64]) then
          Result := TJSONNumber.Create(AValue.AsOrdinal)
        else
          Result := TJSONNumber.Create(AValue.AsInt64);

      tkInt64:
        { UInt64 goes through its decimal text. TJSONNumber has no UInt64
        constructor, so the value would otherwise bind to the Double overload
        and lose precision above 2^53.

        Unchanged by #44, and that was MEASURED rather than reasoned: an Int64 subrange
        reaches AsInt64 by neither of the identity tests above, falls through to the
        tkInt64-to-tkInt64 conversion and comes back exact. Both a 0..10000000000 and a
        -10000000000..-5000000000 encode correctly on all four versions, as do Int64 and
        UInt64 at both ends. }
        if IsUnsigned64(ATypeInfo) then
          Result := TJSONNumber.Create(UIntToStr(AValue.AsUInt64))
        else
          Result := TJSONNumber.Create(AValue.AsInt64);

      tkFloat:
        begin
          { RFC 8259 section 6 defines no NaN or infinity literal, so a non-finite value
          cannot be encoded as JSON at all -- these previously emitted the bare tokens
          NAN and INF, which no conforming parser will read back (#30). Checked once for
          the whole branch so the date/time formats are covered too. ftCurr and ftComp are
          fixed-point and cannot be non-finite, so they are skipped. }
          LFloatType := FloatTypeOf(ATypeInfo);
          if (LFloatType in [ftSingle, ftDouble, ftExtended]) and
            (IsNan(AValue.AsExtended) or IsInfinite(AValue.AsExtended)) then
            raise ENullableConversion.CreateFmt('Cannot encode a non-finite %s as JSON; RFC 8259 has no NaN or infinity literal', [TypeNameOf(ATypeInfo)]);

          if ATypeInfo = System.TypeInfo(TDateTime) then
            Result := TJSONString.Create(DateToISO8601(AValue.AsExtended, FDateTimesAreUTC))
          else if ATypeInfo = System.TypeInfo(TDate) then
            Result := TJSONString.Create(FormatDateTime('yyyy"-"mm"-"dd', AValue.AsExtended))
          else if ATypeInfo = System.TypeInfo(TTime) then
            Result := TJSONString.Create(FormatDateTime('hh":"nn":"ss"."zzz', AValue.AsExtended))
          else if ATypeInfo = System.TypeInfo(Currency) then
            { Currency is a fixed-point 4-decimal scaled Int64. TJSONNumber has no
          Currency constructor, so AsCurrency would bind to the Double overload
          and lose the exact decimal value. Emit its exact text instead. }
            Result := TJSONNumber.Create(CurrToStr(AValue.AsCurrency, TFormatSettings.Invariant))
          else
            { Exact text rather than the Double overload, for the same reason Currency above
            emits its own text: the constructor renders fewer digits than the type holds. }
            Result := TJSONNumber.Create(FloatToJSONText(AValue.AsExtended, LFloatType));
        end;

      tkEnumeration:
        if IsBooleanType(ATypeInfo) then
          Result := TJSONBool.Create(AValue.AsBoolean)
        else
          { Intentional default: emit the raw Delphi identifier as the wire name.
          Callers whose wire name cannot be a legal identifier map it in their
          serializer; there is no generic-correct transform here. See #10. }
          Result := TJSONString.Create(GetEnumName(ATypeInfo, AValue.AsOrdinal));

      tkString, tkLString, tkWString, tkUString, tkChar, tkWChar:
        Result := TJSONString.Create(AValue.AsString);

      tkRecord:
        if ATypeInfo = System.TypeInfo(TGUID) then
          Result := TJSONString.Create(AValue.AsType<TGUID>.ToString)
        else
          raise ENullableConversion.CreateFmt('No JSON mapping for record type %s; encode it with your serializer instead', [TypeNameOf(ATypeInfo)]);
    else
      raise ENullableConversion.CreateFmt('No JSON mapping for %s', [TypeNameOf(ATypeInfo)]);
    end;
  except
    { TWO foreign classes, and the second one corrects a claim this comment used to make.
      The tkFloat branch RAISES deliberately for a non-finite value (#30) and raises
      ENullableConversion directly: the contract class, which these handlers must not
      catch and re-wrap. An ENullableConversion from anywhere inside the case therefore
      passes straight through.

      DateToISO8601 is NOT lenient, which is what this comment asserted before #47 and
      what the absence of a second arm rested on. With DateTimesAreUTC False it calls
      TTimeZone.Local.GetUTCOffset, and GetUtcOffsetInSeconds RAISES ELocalTimeInvalid
      for a wall-clock time of kind lttInvalid -- the hour that does not exist locally on
      the day the clocks spring forward. Measured on 10.4, 11, 12 and 13, both platforms:
      the same raise on all eight. Without this arm that escaped ValueToJSON as a foreign
      class, breaking I-14 for a value the caller has no other way to see coming.

      FormatDateTime, CurrToStr, GetEnumName and FloatToStrF (on a value already known to
      be finite) remain lenient, so there is still no EConvertError arm to test. A future
      branch introducing another FOREIGN raising converter must widen this; one that
      raises ENullableConversion itself needs nothing. }
    on E: ELocalTimeInvalid do
      raise ENullableConversion.CreateFmt(
        'Cannot encode %s "%s" as a local time: that wall-clock time does not exist in time zone "%s" (the daylight-saving gap). Set DateTimesAreUTC to True to emit it unshifted',
        [TypeNameOf(ATypeInfo), DateTimeToStr(AValue.AsExtended), TTimeZone.Local.ID]);
    on E: EInvalidCast do
      raise ENullableConversion.CreateFmt('Cannot encode a %s as %s', [TypeNameOf(AValue.TypeInfo), TypeNameOf(ATypeInfo)]);
  end;
end;

class function TNullableRtti.NumericText(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): string;
begin
  { Accept a JSON number or a quoted numeric string. Some AWS protocols quote
    large longs to preserve precision, so a numeric field may legitimately arrive
    as a JSON string. Anything else is a genuine kind mismatch -- raise the unit's
    own exception rather than letting a hard "as TJSONNumber" cast leak an
    EInvalidCast to the caller.

    THE NUMBER IS READ THROUGH ToJSON, NOT Value, and that is load-bearing rather than a
    style choice. On 10.4 Sydney the Value accessor does not hand back the token -- it
    RENDERS the parsed number -- so a node parsed from 123456789012345.6789 reads back as
    "123456789012346", and High(UInt64) comes back as text TryStrToUInt64 rejects, the
    accessor having already tried to render it as a signed integer. That defeats the
    exact-decimal-text strategy for Currency and UInt64 before TryStrToCurr /
    TryStrToUInt64 ever see the digits (#25). ToJSON returns the token verbatim on every
    supported version; the serialised side was never at fault.

    A TJSONString must still be read through Value: its ToJSON would wrap the digits back
    in the quotes the #7 tolerance exists to see past. The order of these two tests is
    also load-bearing on 10.4-12, where TJSONNumber DESCENDS from TJSONString (#27) and
    so satisfies both. }
  if AJSON is TJSONNumber then
    Result := TJSONNumber(AJSON).ToJSON
  else if AJSON is TJSONString then
    Result := TJSONString(AJSON).Value
  else
    raise ENullableConversion.CreateFmt('Cannot decode a %s as numeric %s', [AJSON.ClassName, TypeNameOf(ATypeInfo)]);
end;

class function TNullableRtti.StringText(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): string;
begin
  { Companion to NumericText for the branches that require a quoted value --
    date/time, non-Boolean enums and TGUID. A hard "as TJSONString" cast here would
    leak an EInvalidCast when the wire sent a number instead, which breaks the I-14
    error contract. Deliberately NOT tolerant: unlike NumericText, which accepts a
    quoted number because AWS really sends large longs that way, there is no
    demonstrated protocol that sends these kinds unquoted.

    TJSONNumber IS EXCLUDED EXPLICITLY, AND THAT IS THE WHOLE OF #27. On 10.4 Sydney, 11
    Alexandria and 12 Athens, TJSONNumber DESCENDS FROM TJSONString, so "is TJSONString"
    was True for a number and every branch above silently accepted one -- the opposite of
    what the paragraph above says this helper does. That was accepted bad WIRE DATA, not a
    misleading message: an unquoted 13 decoded into a TTime as 13:00:00 on those three
    versions, and was refused only on 13 Florence, where the two classes are unrelated.

    Testing the NODE against each class in turn is the only form that compiles on all
    four -- on 13 the classes are so unrelated that comparing the two class types does not
    compile at all -- and the number test cannot be folded into the string test for the
    same reason. Measured across all four versions and both platforms, this is the ONLY
    cross-kind inheritance in System.JSON: TJSONTrue and TJSONFalse descend from TJSONBool
    everywhere (which is correct, and what BooleanOf wants), and nothing descends from
    TJSONNull, TJSONObject or TJSONArray. So no other kind test in this unit needs the
    same treatment -- NumericText already tests TJSONNumber FIRST, which is why the #7
    quoted-number tolerance was never affected. }
  if (AJSON is TJSONString) and not (AJSON is TJSONNumber) then
    Result := TJSONString(AJSON).Value
  else
    raise ENullableConversion.CreateFmt('Cannot decode a %s as %s; a JSON string was expected',
      [AJSON.ClassName, TypeNameOf(ATypeInfo)]);
end;

class function TNullableRtti.BooleanOf(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): Boolean;
begin
  { As above, for the Boolean branch. A quoted "true" or a 1/0 is rejected rather
    than coerced -- widening what the decoder accepts is out of scope here; this only
    fixes which exception class a rejection raises. }
  if AJSON is TJSONBool then
    Result := TJSONBool(AJSON).AsBoolean
  else
    raise ENullableConversion.CreateFmt('Cannot decode a %s as %s; a JSON boolean was expected',
      [AJSON.ClassName, TypeNameOf(ATypeInfo)]);
end;

class function TNullableRtti.ScalarText(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): string;
begin
  { Companion to NumericText / StringText for the string and character branches. Those
    read AJSON.Value directly rather than requiring a TJSONString, because a JSON number
    decoding into a string field as its token text is tolerated behaviour that #19
    deliberately kept. The hazard is that TJSONValue.Value returns an EMPTY STRING for a
    TJSONObject and a TJSONArray, so a structurally wrong payload was not rejected -- it
    silently overwrote the destination with '' and marked it present. On a PATCH surface
    (what TTriState<T> exists for) that erases stored data with nothing for a caller
    handling ENullableConversion to catch.

    Containers are the ONLY kinds excluded here. Every scalar coercion the decoder
    already tolerated -- a number, a bool -- still reaches AJSON.Value unchanged; this
    widens nothing and narrows only the two kinds that have no scalar text at all. }
  if (AJSON is TJSONObject) or (AJSON is TJSONArray) then
    raise ENullableConversion.CreateFmt('Cannot decode a %s as %s; a JSON scalar was expected',
      [AJSON.ClassName, TypeNameOf(ATypeInfo)]);
  Result := AJSON.Value;
end;

class function TNullableRtti.BooleanOrdinal(ATypeInfo: PTypeInfo; AValue: Boolean): Int64;
begin
  { The ordinal that represents AValue in the REQUESTED Boolean type. The four types
    IsBooleanType accepts do not agree on True: the standard Boolean uses 1, while
    ByteBool / WordBool / LongBool use all-bits-set, matching the Windows BOOL and
    VARIANT_BOOL convention. Storing Ord(True) = 1 into a LongBool field therefore
    produced a value that TESTS as true but is not the one the compiler builds, so an
    encode/decode round trip came back unequal and broke the core equality guarantee
    (I-5) -- `TEqualityComparer<T>.Default` compares these types bitwise, unlike Delphi's
    own `=` operator, which treats any non-zero as true (#31).

    The representation is asked of the compiler rather than written as a literal -1, so
    this cannot drift if a future compiler changes the convention. Verified identical on
    10.4 Sydney and 13 Florence. False is 0 in every one of them. }
  if not AValue then
    Exit(0);

  if ATypeInfo = System.TypeInfo(Boolean) then
    Result := TValue.From<Boolean>(True).AsOrdinal
  else if ATypeInfo = System.TypeInfo(ByteBool) then
    Result := TValue.From<ByteBool>(True).AsOrdinal
  else if ATypeInfo = System.TypeInfo(WordBool) then
    Result := TValue.From<WordBool>(True).AsOrdinal
  else if ATypeInfo = System.TypeInfo(LongBool) then
    Result := TValue.From<LongBool>(True).AsOrdinal
  else
    { Unreachable while IsBooleanType gates every caller, and typed ENullableConversion
      rather than left to fall through, so a fifth Boolean type added to IsBooleanType
      without updating this function fails loudly instead of silently decoding as 1. }
    raise ENullableConversion.CreateFmt('No Boolean representation known for %s', [TypeNameOf(ATypeInfo)]);
end;

class function TNullableRtti.FloatTypeOf(ATypeInfo: PTypeInfo): TFloatType;
begin
  { Only meaningful for tkFloat; every caller is already inside that branch. ftCurr and
    ftComp come back for the fixed-point types, which is how the non-finite and
    round-trip handling below skips them -- they have no NaN and no binary rounding. }
  Result := GetTypeData(ATypeInfo)^.FloatType;
end;

class function TNullableRtti.FloatToJSONText(const AValue: Extended; AFloatType: TFloatType): string;
var
  LLow, LHigh, I: Integer;
  LBack: Extended;
  LRoundTrips: Boolean;
begin
  { SHORTEST text that parses back to the same value. TJSONNumber.Create(Double) rendered
    fewer significant digits than the type carries, so the Double immediately above 1 came
    out as "1" and the value was lost (#30).

    Walking up from the shortest sufficient width rather than always emitting the maximum
    is what keeps ordinary values readable: 0.1 stays "0.1" instead of becoming
    "0.10000000000000001", while 1.0000000000000002 gets the 17 digits it actually needs.
    The upper bounds are the standard round-trip widths: 9 for Single, 17 for Double.

    EXTENDED IS DELIBERATELY FORMATTED AT DOUBLE PRECISION, which is a real limit rather
    than an oversight. FloatToStrF cannot render more -- measured on 13 Florence Win32,
    where an 80-bit value of 1 + 1e-18 comes back as the text "1" at EVERY width from 15
    to 21 -- so a wider arm would promise an exactness the RTL cannot deliver and would
    silently emit "1" for a value that is not 1. Double precision is also what JSON
    interoperability assumes in practice (RFC 8259 section 6 names IEEE 754 binary64), so
    a consumer reading these numbers would not preserve the extra bits anyway. }
  case AFloatType of
    ftSingle: begin LLow := 7;  LHigh := 9;  end;
  else
    { ftDouble, its date/time aliases, and ftExtended -- see above. }
    begin LLow := 15; LHigh := 17; end;
  end;

  for I := LLow to LHigh do
  begin
    Result := FloatToStrF(AValue, ffGeneral, I, 0, TFormatSettings.Invariant);
    if not TryStrToFloat(Result, LBack, TFormatSettings.Invariant) then
      Continue;
    case AFloatType of
      ftSingle: LRoundTrips := Single(LBack) = Single(AValue);
    else
      { Compared AS Double, including for Extended -- that is the precision being
        promised, so comparing at a width the formatter cannot reach would never
        terminate the loop. }
      LRoundTrips := Double(LBack) = Double(AValue);
    end;
    if LRoundTrips then
      Exit;
  end;
end;

class function TNullableRtti.JSONToValue(ATypeInfo: PTypeInfo; const AJSON: TJSONValue): TValue;
var
  LText: string;
  LOrdinal: Integer;
  LFS: TFormatSettings;
  LI64: Int64;
  LU64: UInt64;
  LCur: Currency;
  LDbl: Double;
  LDateTime: TDateTime;
  LParsed: TValue;
  LRangeError: string;
begin
  if ATypeInfo = nil then
    raise ENullableConversion.Create('Cannot decode a value with no type information');
  if (AJSON = nil) or (AJSON is TJSONNull) then
    raise ENullableConversion.Create('Cannot decode JSON null as a value; test for null first');

  case ATypeInfo^.Kind of
    tkInteger:
      begin
        { tkInteger spans Byte..Cardinal and every declared subrange of them. FromOrdinal
          stores the low bytes with no bounds check, so an out-of-range value truncates
          silently. #8 added a check here but derived the limits from OrdType alone, which
          is the STORAGE width: a subrange declared 1..12 was checked against -128..127
          and accepted 13 (#26). The one checked conversion decides the bounds now, from
          the declared Min/Max, so this branch no longer carries limits of its own. }
        LText := NumericText(ATypeInfo, AJSON);
        if not TryStrToInt64(LText, LI64) then
          raise ENullableConversion.CreateFmt('"%s" is not a valid integer for %s', [LText, TypeNameOf(ATypeInfo)]);
        { The range message this branch has always produced, rather than the one
          TryCheckedCast composes: an Int64 source into a tkInteger target cannot fail for
          any OTHER reason -- the RTL has a conversion for that pair on every supported
          version -- so there is nothing here for a second arm to report. }
        if not TryCheckedCast(TValue.From<Int64>(LI64), ATypeInfo, Result, LRangeError) then
          raise ENullableConversion.CreateFmt('JSON value %d is out of range for %s', [LI64, TypeNameOf(ATypeInfo)]);
      end;

    tkInt64:
      begin
        { Parsed in the target's own signedness so the full Int64 and UInt64 ranges
          survive, then put through the same checked conversion as tkInteger -- an Int64
          SUBRANGE is declarable and wraps identically (measured: Int64 20000000000 cast
          into a declared 0..10000000000 stored 20000000000), and Int64 and UInt64
          themselves take the identical-type short circuit, so nothing is narrowed for
          them. }
        LText := NumericText(ATypeInfo, AJSON);
        if IsUnsigned64(ATypeInfo) then
        begin
          if not TryStrToUInt64(LText, LU64) then
            raise ENullableConversion.CreateFmt('"%s" is not a valid UInt64', [LText]);
          LParsed := TValue.From<UInt64>(LU64);
        end
        else
        begin
          if not TryStrToInt64(LText, LI64) then
            raise ENullableConversion.CreateFmt('"%s" is not a valid Int64', [LText]);
          LParsed := TValue.From<Int64>(LI64);
        end;
        if not TryCheckedCast(LParsed, ATypeInfo, Result, LRangeError) then
          raise ENullableConversion.CreateFmt('"%s" is out of range for %s', [LText, TypeNameOf(ATypeInfo)]);
      end;

    tkFloat:
      if ATypeInfo = System.TypeInfo(TDateTime) then
      begin
        LText := StringText(ATypeInfo, AJSON);
        if not TryISO8601ToDate(LText, LDateTime, FDateTimesAreUTC) then
          raise ENullableConversion.CreateFmt('"%s" is not a valid ISO 8601 date-time for %s', [LText, TypeNameOf(ATypeInfo)]);
        Result := TValue.From<TDateTime>(LDateTime);
      end
      else if ATypeInfo = System.TypeInfo(TDate) then
      begin
        { Parse the ISO text ValueToJSON produced ('yyyy-mm-dd'). Invariant uses
          '/' as the date separator, so it cannot parse a '-'-separated ISO date. }
        LFS := TFormatSettings.Invariant;
        LFS.DateSeparator := '-';
        LFS.ShortDateFormat := 'yyyy-MM-dd';
        LText := StringText(ATypeInfo, AJSON);
        if not TryStrToDate(LText, LDateTime, LFS) then
          raise ENullableConversion.CreateFmt('"%s" is not a valid ISO date for %s', [LText, TypeNameOf(ATypeInfo)]);
        Result := TValue.From<TDate>(LDateTime);
      end
      else if ATypeInfo = System.TypeInfo(TTime) then
      begin
        { Matches the 'hh:nn:ss.zzz' ISO text ValueToJSON produced. }
        LFS := TFormatSettings.Invariant;
        LFS.TimeSeparator := ':';
        LFS.ShortTimeFormat := 'HH:mm';
        LFS.LongTimeFormat := 'HH:mm:ss.zzz';
        LText := StringText(ATypeInfo, AJSON);
        if not TryStrToTime(LText, LDateTime, LFS) then
          raise ENullableConversion.CreateFmt('"%s" is not a valid ISO time for %s', [LText, TypeNameOf(ATypeInfo)]);
        Result := TValue.From<TTime>(LDateTime);
      end
      else if ATypeInfo = System.TypeInfo(Currency) then
      begin
        { Parse the raw token text, not AsDouble, so the exact 4-decimal value
          survives (mirror of the CurrToStr encode above). }
        LText := NumericText(ATypeInfo, AJSON);
        if not TryStrToCurr(LText, LCur, TFormatSettings.Invariant) then
          raise ENullableConversion.CreateFmt('"%s" is not a valid Currency', [LText]);
        Result := TValue.From<Currency>(LCur);
      end
      else
      begin
        LText := NumericText(ATypeInfo, AJSON);
        if not TryStrToFloat(LText, LDbl, TFormatSettings.Invariant) then
          raise ENullableConversion.CreateFmt('"%s" is not a valid number for %s', [LText, TypeNameOf(ATypeInfo)]);

        { Reject HERE rather than leaving the narrowing to the caller's unbox. Before this,
          1e39 into a Single leaked EOverflow on 10.4 and 11 and silently became +Inf on 12
          and 13 -- a value the wire never contained (#30). Non-finite input is refused for
          the same reason the encoder refuses to emit it: JSON has no literal for it, so it
          can only have arrived through the quoted-numeric tolerance or an overflow. }
        if IsNan(LDbl) or IsInfinite(LDbl) then
          raise ENullableConversion.CreateFmt('"%s" is not a finite number for %s', [LText, TypeNameOf(ATypeInfo)]);

        if FloatTypeOf(ATypeInfo) = ftSingle then
        begin
          if Abs(LDbl) > MaxSingle then
            raise ENullableConversion.CreateFmt('"%s" is out of range for %s', [LText, TypeNameOf(ATypeInfo)]);
          { Returned AS the target type, so the caller's TryAsType / TryCast is exact
            rather than a second narrowing that could overflow again. }
          Result := TValue.From<Single>(LDbl);
        end
        else
          Result := TValue.From<Double>(LDbl);
      end;

    tkEnumeration:
      if IsBooleanType(ATypeInfo) then
        { BooleanOrdinal, not Ord(): the extended Boolean types do not represent True as
          1, so Ord() produced a value that tested as true but compared unequal to the
          original after a round trip (#31). }
        Result := TValue.FromOrdinal(ATypeInfo, BooleanOrdinal(ATypeInfo, BooleanOf(ATypeInfo, AJSON)))
      else
      begin
        LText := StringText(ATypeInfo, AJSON);
        LOrdinal := GetEnumValue(ATypeInfo, LText);
        if LOrdinal < 0 then
          raise ENullableConversion.CreateFmt('%s is not a member of %s', [LText, TypeNameOf(ATypeInfo)]);
        Result := TValue.FromOrdinal(ATypeInfo, LOrdinal);
      end;

    tkString, tkLString, tkWString, tkUString:
      begin
        { ScalarText (not StringText) on purpose: a JSON number decodes into a string
          field as its token text, which is existing tolerated behaviour. ScalarText
          keeps that tolerance and only rejects the container kinds, whose .Value is an
          empty string (#29). Only the cast is guarded beyond that, so a failure raises
          ENullableConversion instead of EInvalidCast. }
        LText := ScalarText(ATypeInfo, AJSON);
        if not TValue.From<string>(LText).TryCast(ATypeInfo, Result) then
          raise ENullableConversion.CreateFmt('Cannot decode "%s" as %s', [LText, TypeNameOf(ATypeInfo)]);
      end;

    tkChar, tkWChar:
      begin
        { A TValue holding a string will not Cast to a character type, so take
          the first character explicitly. A container is rejected by ScalarText rather
          than falling through to the empty-string guard below, which would otherwise
          report "an empty JSON string" for a payload that was never a string (#29). }
        LText := ScalarText(ATypeInfo, AJSON);
        if LText.IsEmpty then
          raise ENullableConversion.CreateFmt('Cannot decode an empty JSON string as %s', [TypeNameOf(ATypeInfo)]);
        Result := TValue.FromOrdinal(ATypeInfo, Ord(LText.Chars[0]));
      end;

    tkRecord:
      if ATypeInfo = System.TypeInfo(TGUID) then
      begin
        LText := StringText(ATypeInfo, AJSON);
        { StringToGUID has no Try counterpart on the 10.4 floor, so the EConvertError
          it raises on a malformed GUID is translated here rather than escaping. }
        try
          Result := TValue.From<TGUID>(StringToGUID(LText));
        except
          on E: EConvertError do
            raise ENullableConversion.CreateFmt('"%s" is not a valid GUID for %s', [LText, TypeNameOf(ATypeInfo)]);
        end;
      end
      else
        raise ENullableConversion.CreateFmt('No JSON mapping for record type %s; decode it with your serializer instead', [TypeNameOf(ATypeInfo)]);
    else
      raise ENullableConversion.CreateFmt('No JSON mapping for %s', [TypeNameOf(ATypeInfo)]);
  end;
end;


end.

