unit Test.radNullable.Aliases;

(*
  Instantiation coverage for every declared alias in radNullable.pas.

  Before the generic dedupe fix in radCodeCoverage, an alias that was never
  instantiated at runtime inflated the coverage denominator, so the headline
  percentage surfaced this gap. Now that unit totals are deduped per source line,
  an alias that never runs costs nothing in the report -- the metric can no longer
  detect it. Hence these tests: the guarantee has to be asserted rather than
  inferred from a number.

  This is not box-ticking. In Delphi each closed instantiation is separately
  generated code, and a type argument can break one without touching the others:
  TGUID has no relational operators, and CompareTo only compiles for it because
  TComparer<T>.Default falls back to a binary compare.

  Each contract walk covers one T end to end, so a failure names the offending
  type rather than just the line.
*)

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TAliasCoverageTests = class
  public
    [Test] procedure EveryNullableAliasHonoursTheContract;
    [Test] procedure EveryTriStateAliasHonoursTheContract;
    [Test] procedure AliasesDenoteTheExercisedInstantiations;

    { #23. A 1-byte T makes SizeOf(TNullable<T>) 2, which tripped a 10.4 Sydney Win32
      codegen defect in every routine taking the record as a `const` parameter. Boolean
      was simply the only declared alias in that class, so the walk above was the test
      that happened to crash -- the hazard is the SIZE, not the type. }
    [Test] procedure OneBytePayloadsHonourTheContract;
  end;

implementation

uses
  System.SysUtils,
  System.TypInfo,
  System.DateUtils,
  System.Generics.Defaults,
  radNullable;

type
  { Delphi does not permit type parameters on a standalone routine (E2530), so each
    per-type contract walk lives as a static method on a generic class. Declared in
    the IMPLEMENTATION section: a generic type declared in the interface may not
    reference implementation-local symbols (E2506), and keeping these private side-
    steps that restriction entirely. }
  TNullableContract<T> = class
  public
    { ASample and AOther must differ, and ASample must differ from Default(T), so
      the null-vs-default cases are meaningful rather than coincidentally equal. }
    class procedure Run(const ASample, AOther: T); static;
  end;

  TTriStateContract<T> = class
  public
    class procedure Run(const ASample: T); static;
  end;

class procedure TNullableContract<T>.Run(const ASample, AOther: T);
var
  N, M, LNull: TNullable<T>;
  LOut: T;
  LCmp: IEqualityComparer<T>;
  LLabel: string;
  LRaised: Boolean;
begin
  LCmp := TEqualityComparer<T>.Default;
  LLabel := GetTypeName(TypeInfo(T)) + ': ';

  // I-1: a freshly declared local reads null rather than stack garbage.
  Assert.IsTrue(N.IsNull, LLabel + 'a fresh nullable must read null');
  Assert.IsFalse(N.HasValue, LLabel + 'a fresh nullable must not have a value');

  // I-3: implicit in, explicit out.
  N := ASample;
  Assert.IsTrue(N.HasValue, LLabel + 'an implicit lift must set HasValue');
  Assert.IsTrue(LCmp.Equals(T(N), ASample), LLabel + 'an explicit unwrap must return the value');

  M := TNullable<T>.Create(AOther);
  LNull := TNullable<T>.Null;
  Assert.IsTrue(LNull.IsNull, LLabel + 'Null must produce a null instance');

  // Lenient access.
  Assert.IsTrue(N.TryGetValue(LOut), LLabel + 'TryGetValue must succeed when set');
  Assert.IsTrue(LCmp.Equals(LOut, ASample), LLabel + 'TryGetValue must yield the value');
  Assert.IsFalse(LNull.TryGetValue(LOut), LLabel + 'TryGetValue must fail when null');
  Assert.IsTrue(LCmp.Equals(LOut, Default(T)), LLabel + 'TryGetValue must yield Default(T) when null');
  Assert.IsTrue(LCmp.Equals(N.ValueOrDefault, ASample), LLabel + 'ValueOrDefault must return the value');
  Assert.IsTrue(LCmp.Equals(LNull.ValueOrDefault, Default(T)), LLabel + 'ValueOrDefault must return Default(T)');
  Assert.IsTrue(LCmp.Equals(N.ValueOrDefault(AOther), ASample), LLabel + 'ValueOrDefault(x) must prefer the value');
  Assert.IsTrue(LCmp.Equals(LNull.ValueOrDefault(ASample), ASample), LLabel + 'ValueOrDefault(x) must fall back');

  // I-5: .NET equality -- null equals null.
  Assert.IsTrue(N.Equals(TNullable<T>.Create(ASample)), LLabel + 'equal values must be Equals');
  Assert.IsFalse(N.Equals(M), LLabel + 'different values must not be Equals');
  Assert.IsTrue(LNull.Equals(TNullable<T>.Null), LLabel + 'null = null must be True');
  Assert.IsFalse(N.Equals(LNull), LLabel + 'a value must not equal null');
  Assert.IsTrue(N.Equals(ASample), LLabel + 'the Equals(T) overload must match');

  // I-5: total order with null below every value.
  Assert.IsTrue(LNull.CompareTo(TNullable<T>.Null) = 0, LLabel + 'two nulls must compare equal');
  Assert.IsTrue(LNull.CompareTo(N) < 0, LLabel + 'null must sort below a value');
  Assert.IsTrue(N.CompareTo(LNull) > 0, LLabel + 'a value must sort above null');
  Assert.IsTrue(N.CompareTo(TNullable<T>.Create(ASample)) = 0, LLabel + 'equal values must compare equal');
  Assert.IsTrue(LNull.GetHashCode = 0, LLabel + 'null must hash to 0');
  Assert.IsTrue(N.GetHashCode = TNullable<T>.Create(ASample).GetHashCode, LLabel + 'equal values must hash equal');

  // I-4: every operator shape must resolve for this T.
  Assert.IsTrue(N = TNullable<T>.Create(ASample), LLabel + 'TNullable = TNullable');
  Assert.IsFalse(N <> TNullable<T>.Create(ASample), LLabel + 'TNullable <> TNullable');
  Assert.IsTrue(N = ASample, LLabel + 'TNullable = T');
  Assert.IsTrue(ASample = N, LLabel + 'T = TNullable');
  Assert.IsTrue(N <> AOther, LLabel + 'TNullable <> T');
  Assert.IsTrue(AOther <> N, LLabel + 'T <> TNullable');
  Assert.IsTrue(LNull = NullValue, LLabel + 'TNullable = NullValue');
  Assert.IsTrue(NullValue = LNull, LLabel + 'NullValue = TNullable');
  Assert.IsTrue(N <> NullValue, LLabel + 'TNullable <> NullValue');
  Assert.IsTrue(NullValue <> N, LLabel + 'NullValue <> TNullable');
  Assert.IsTrue(LNull < N, LLabel + 'null is less than a value');
  Assert.IsTrue(LNull <= N, LLabel + 'null is less than or equal to a value');
  Assert.IsTrue(N > LNull, LLabel + 'a value is greater than null');
  Assert.IsTrue(N >= LNull, LLabel + 'a value is greater than or equal to null');

  // I-7: Clear releases the stored value, not just the flag.
  N.Clear;
  Assert.IsTrue(N.IsNull, LLabel + 'Clear must return the instance to null');
  Assert.IsTrue(LCmp.Equals(N.ValueOrDefault, Default(T)), LLabel + 'Clear must reset the stored value');

  { A manual try/except rather than Assert.WillRaise: an anonymous method capturing
    a T-typed local inside a generic method is the one construct here that risks a
    compiler issue across the supported range, and it buys nothing. }
  LRaised := False;
  try
    LOut := LNull.Value;
  except
    on E: ENullableValueMissing do
      LRaised := True;
  end;
  Assert.IsTrue(LRaised, LLabel + 'Value must raise ENullableValueMissing when null');
  Assert.IsTrue(LCmp.Equals(LOut, Default(T)), LLabel + 'the sink must be untouched by the raise');

  // I-8: the ready-made comparers must resolve and behave for this T.
  Assert.IsTrue(TNullableComparer<T>.DefaultEquality.Equals(
    TNullable<T>.Create(ASample), TNullable<T>.Create(ASample)),
    LLabel + 'DefaultEquality must match equal values');
  Assert.IsTrue(TNullableComparer<T>.DefaultOrdering.Compare(
    TNullable<T>.Null, TNullable<T>.Create(ASample)) < 0,
    LLabel + 'DefaultOrdering must sort null below a value');
end;

class procedure TTriStateContract<T>.Run(const ASample: T);
var
  V: TTriState<T>;
  LOut: T;
  LCmp: IEqualityComparer<T>;
  LLabel: string;
  LRaised: Boolean;
begin
  LCmp := TEqualityComparer<T>.Default;
  LLabel := GetTypeName(TypeInfo(T)) + ': ';

  // I-13: the zero/Initialize state is Unset.
  Assert.IsTrue(V.IsUnset, LLabel + 'a fresh tri-state must read Unset');
  Assert.IsFalse(V.IsSet, LLabel + 'Unset must not be IsSet');
  Assert.IsFalse(V.IsNull, LLabel + 'Unset is not Null');
  Assert.IsFalse(V.HasValue, LLabel + 'Unset has no value');

  V := ASample;
  Assert.IsTrue(V.HasValue, LLabel + 'an implicit lift must reach the Value state');
  Assert.IsTrue(V.IsSet, LLabel + 'Value must be IsSet');
  Assert.IsFalse(V.IsUnset, LLabel + 'Value is not Unset');
  Assert.IsFalse(V.IsNull, LLabel + 'Value is not Null');
  Assert.IsTrue(LCmp.Equals(V.Value, ASample), LLabel + 'Value must return the lifted value');
  Assert.IsTrue(V.Nullable.HasValue, LLabel + 'the composed nullable must agree');

  V := NullValue;
  Assert.IsTrue(V.IsNull, LLabel + 'the sentinel must reach the Null state');
  Assert.IsTrue(V.IsSet, LLabel + 'Null participates in the payload');
  Assert.IsFalse(V.HasValue, LLabel + 'Null holds no value');
  Assert.IsFalse(V.IsUnset, LLabel + 'Null is not Unset');
  Assert.IsTrue(V.Nullable.IsNull, LLabel + 'the composed nullable must be null');

  { LOut must be initialized first: for a non-managed T it is stack garbage, so
    asserting it below would otherwise read an undefined value (W1036). }
  LOut := Default(T);
  LRaised := False;
  try
    LOut := V.Value;
  except
    on E: ENullableValueMissing do
      LRaised := True;
  end;
  Assert.IsTrue(LRaised, LLabel + 'Value must raise when Null');
  Assert.IsTrue(LCmp.Equals(LOut, Default(T)), LLabel + 'the raise must happen before the sink is written');

  Assert.IsTrue(LCmp.Equals(V.ValueOrDefault, Default(T)), LLabel + 'ValueOrDefault must yield Default(T) when Null');
  Assert.IsTrue(LCmp.Equals(V.ValueOrDefault(ASample), ASample), LLabel + 'ValueOrDefault(x) must fall back when Null');

  V := TTriState<T>.Create(ASample);
  Assert.IsTrue(V.HasValue, LLabel + 'Create must reach the Value state');
  Assert.IsTrue(LCmp.Equals(V.ValueOrDefault, ASample), LLabel + 'ValueOrDefault must return the value');

  V := TTriState<T>.Null;
  Assert.IsTrue(V.IsNull, LLabel + 'the Null factory must reach the Null state');

  V := TTriState<T>.Unset;
  Assert.IsTrue(V.IsUnset, LLabel + 'the Unset factory must reach the Unset state');

  V := ASample;
  V.Clear;
  Assert.IsTrue(V.IsUnset, LLabel + 'Clear must return the instance to Unset');
  Assert.IsTrue(LCmp.Equals(V.ValueOrDefault, Default(T)), LLabel + 'Clear must reset the stored value');
end;

{ TAliasCoverageTests }

procedure TAliasCoverageTests.EveryNullableAliasHonoursTheContract;
begin
  { One walk per declared TNullable* alias. Boolean deliberately samples True so it
    differs from Default(Boolean). }
  TNullableContract<string>.Run('alpha', 'beta');
  TNullableContract<Boolean>.Run(True, False);
  TNullableContract<Integer>.Run(7, 9);
  TNullableContract<Int64>.Run(Int64(7), Int64(9));
  TNullableContract<Single>.Run(Single(1.5), Single(2.5));
  TNullableContract<Double>.Run(1.5, 2.5);
  TNullableContract<Currency>.Run(1.25, 2.5);
  TNullableContract<TDate>.Run(EncodeDate(2026, 1, 2), EncodeDate(2026, 3, 4));
  TNullableContract<TTime>.Run(EncodeTime(1, 2, 3, 0), EncodeTime(4, 5, 6, 0));
  TNullableContract<TDateTime>.Run(EncodeDateTime(2026, 1, 2, 3, 4, 5, 0),
                                   EncodeDateTime(2026, 6, 7, 8, 9, 10, 0));
  TNullableContract<TGUID>.Run(StringToGUID('{11111111-1111-1111-1111-111111111111}'),
                               StringToGUID('{22222222-2222-2222-2222-222222222222}'));

  { The extended Booleans (#42). Like Boolean above they sample True so the value differs
    from Default(T). Their comparison runs through the I-5 addendum normalisation rather
    than straight to TEqualityComparer, so walking the full contract here is what proves
    that path holds for every member and not just the ones #41 asserted directly. }
  TNullableContract<ByteBool>.Run(True, False);
  TNullableContract<WordBool>.Run(True, False);
  TNullableContract<LongBool>.Run(True, False);
end;

procedure TAliasCoverageTests.EveryTriStateAliasHonoursTheContract;
begin
  TTriStateContract<string>.Run('alpha');
  TTriStateContract<Boolean>.Run(True);
  TTriStateContract<Integer>.Run(7);
  TTriStateContract<Int64>.Run(Int64(7));
  TTriStateContract<Single>.Run(Single(1.5));
  TTriStateContract<Double>.Run(1.5);
  TTriStateContract<Currency>.Run(1.25);
  TTriStateContract<TDate>.Run(EncodeDate(2026, 1, 2));
  TTriStateContract<TTime>.Run(EncodeTime(1, 2, 3, 0));
  TTriStateContract<TDateTime>.Run(EncodeDateTime(2026, 1, 2, 3, 4, 5, 0));
  TTriStateContract<TGUID>.Run(StringToGUID('{11111111-1111-1111-1111-111111111111}'));
  TTriStateContract<ByteBool>.Run(True);
  TTriStateContract<WordBool>.Run(True);
  TTriStateContract<LongBool>.Run(True);
end;

procedure TAliasCoverageTests.AliasesDenoteTheExercisedInstantiations;
begin
  { Pins each alias to the instantiation the walks above actually drive. If an alias
    is ever repointed at a different type argument it would otherwise go quietly
    untested again -- which the coverage percentage can no longer catch. }
  Assert.IsTrue(TypeInfo(TNullableString)   = TypeInfo(TNullable<string>),    'TNullableString');
  Assert.IsTrue(TypeInfo(TNullableBoolean)  = TypeInfo(TNullable<Boolean>),   'TNullableBoolean');
  Assert.IsTrue(TypeInfo(TNullableInteger)  = TypeInfo(TNullable<Integer>),   'TNullableInteger');
  Assert.IsTrue(TypeInfo(TNullableInt64)    = TypeInfo(TNullable<Int64>),     'TNullableInt64');
  Assert.IsTrue(TypeInfo(TNullableSingle)   = TypeInfo(TNullable<Single>),    'TNullableSingle');
  Assert.IsTrue(TypeInfo(TNullableDouble)   = TypeInfo(TNullable<Double>),    'TNullableDouble');
  Assert.IsTrue(TypeInfo(TNullableCurrency) = TypeInfo(TNullable<Currency>),  'TNullableCurrency');
  Assert.IsTrue(TypeInfo(TNullableDate)     = TypeInfo(TNullable<TDate>),     'TNullableDate');
  Assert.IsTrue(TypeInfo(TNullableTime)     = TypeInfo(TNullable<TTime>),     'TNullableTime');
  Assert.IsTrue(TypeInfo(TNullableDateTime) = TypeInfo(TNullable<TDateTime>), 'TNullableDateTime');
  Assert.IsTrue(TypeInfo(TNullableGuid)     = TypeInfo(TNullable<TGUID>),     'TNullableGuid');
  Assert.IsTrue(TypeInfo(TNullableByteBool) = TypeInfo(TNullable<ByteBool>),  'TNullableByteBool');
  Assert.IsTrue(TypeInfo(TNullableWordBool) = TypeInfo(TNullable<WordBool>),  'TNullableWordBool');
  Assert.IsTrue(TypeInfo(TNullableLongBool) = TypeInfo(TNullable<LongBool>),  'TNullableLongBool');

  Assert.IsTrue(TypeInfo(TTriStateString)   = TypeInfo(TTriState<string>),    'TTriStateString');
  Assert.IsTrue(TypeInfo(TTriStateBoolean)  = TypeInfo(TTriState<Boolean>),   'TTriStateBoolean');
  Assert.IsTrue(TypeInfo(TTriStateInteger)  = TypeInfo(TTriState<Integer>),   'TTriStateInteger');
  Assert.IsTrue(TypeInfo(TTriStateInt64)    = TypeInfo(TTriState<Int64>),     'TTriStateInt64');
  Assert.IsTrue(TypeInfo(TTriStateSingle)   = TypeInfo(TTriState<Single>),    'TTriStateSingle');
  Assert.IsTrue(TypeInfo(TTriStateDouble)   = TypeInfo(TTriState<Double>),    'TTriStateDouble');
  Assert.IsTrue(TypeInfo(TTriStateCurrency) = TypeInfo(TTriState<Currency>),  'TTriStateCurrency');
  Assert.IsTrue(TypeInfo(TTriStateDate)     = TypeInfo(TTriState<TDate>),     'TTriStateDate');
  Assert.IsTrue(TypeInfo(TTriStateTime)     = TypeInfo(TTriState<TTime>),     'TTriStateTime');
  Assert.IsTrue(TypeInfo(TTriStateDateTime) = TypeInfo(TTriState<TDateTime>), 'TTriStateDateTime');
  Assert.IsTrue(TypeInfo(TTriStateGuid)     = TypeInfo(TTriState<TGUID>),     'TTriStateGuid');
  Assert.IsTrue(TypeInfo(TTriStateByteBool) = TypeInfo(TTriState<ByteBool>),  'TTriStateByteBool');
  Assert.IsTrue(TypeInfo(TTriStateWordBool) = TypeInfo(TTriState<WordBool>),  'TTriStateWordBool');
  Assert.IsTrue(TypeInfo(TTriStateLongBool) = TypeInfo(TTriState<LongBool>),  'TTriStateLongBool');
end;

procedure TAliasCoverageTests.OneBytePayloadsHonourTheContract;
begin
  { Every 1-byte T, not just the one with a declared alias. On 10.4 Sydney Win32 each of
    these produced a 2-byte record, and every routine taking it as a `const` parameter
    stored a 4-byte reference into the 2-byte spill slot, clobbering the saved EBP (#23).
    The full contract walk is the probe because the faulting routines were the operators,
    which delegate to Equals / CompareTo -- so equality, every operator shape and the
    supplied comparer all have to run, for each of these types. }
  TNullableContract<Boolean>.Run(True, False);
  TNullableContract<ByteBool>.Run(ByteBool(True), ByteBool(False));
  TNullableContract<Byte>.Run(1, 2);
  TNullableContract<ShortInt>.Run(1, -1);
  TNullableContract<AnsiChar>.Run('a', 'b');

{$IF Defined(WIN32) and (CompilerVersion = 34.0)}
  { The workaround is a SIZE guarantee, so assert the size directly rather than relying
    on the crash reproducing. The corruption is SILENT whenever the clobbered frame
    pointer is never dereferenced before the process exits -- the walks above returned
    correct answers even while corrupting the caller's frame -- so a run that merely
    passes proves nothing on its own. A 2-byte instance here means the padding was
    dropped from radNullable.pas. }
  Assert.IsTrue(SizeOf(TNullable<Boolean>) >= 4,
    'SizeOf(TNullable<Boolean>) must be >= 4 on 10.4 Win32 -- the #23 padding was removed');
  Assert.IsTrue(SizeOf(TNullable<Byte>) >= 4,
    'SizeOf(TNullable<Byte>) must be >= 4 on 10.4 Win32 -- the #23 padding was removed');
  Assert.IsTrue(SizeOf(TTriState<Boolean>) >= 4,
    'SizeOf(TTriState<Boolean>) must be >= 4 on 10.4 Win32 -- the #23 padding was removed');
{$IFEND}
end;

initialization
  TDUnitX.RegisterTestFixture(TAliasCoverageTests);

end.
