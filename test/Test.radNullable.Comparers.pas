unit Test.radNullable.Comparers;

(*
  Coverage for the ready-made comparer set (radNullable.pas, issue #15):
  the cached generic accessors TNullableComparer<T>.DefaultEquality /
  DefaultOrdering and the named scalar equality accessors
  (NullableStringComparer ...).

  Maps back to design invariants I-5 (null sorts below every value) and I-8
  (TNullableComparer is the correct key/sort comparer for a nullable).
*)

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TNullableComparerSetTests = class
  public
    // Cached singletons -- repeated calls for the same T return the same instance
    [Test] procedure DefaultEqualityIsCachedSingleton;
    [Test] procedure DefaultOrderingIsCachedSingleton;
    [Test] procedure DifferentTHaveDistinctSingletons;

    // Named scalar accessors forward to the shared equality comparer
    [Test] procedure NamedAccessorReturnsSharedEqualityComparer;

    // I-8 : the equality comparer works as a dictionary key (managed T)
    [Test] procedure NamedComparerCollidesEqualStringKeys;
    [Test] procedure DefaultEqualityHonoursNullEquality;

    // I-5 : the ordering comparer sorts null below every value
    [Test] procedure DefaultOrderingSortsNullBelowValue;
  end;

implementation

uses
  System.SysUtils,
  System.Generics.Defaults,
  System.Generics.Collections,
  radNullable;

{ TNullableComparerSetTests }

procedure TNullableComparerSetTests.DefaultEqualityIsCachedSingleton;
var
  A, B: IEqualityComparer<TNullable<Integer>>;
begin
  A := TNullableComparer<Integer>.DefaultEquality;
  B := TNullableComparer<Integer>.DefaultEquality;
  Assert.IsTrue(Pointer(A) = Pointer(B), 'DefaultEquality must return the same cached instance for the same T');
end;

procedure TNullableComparerSetTests.DefaultOrderingIsCachedSingleton;
var
  A, B: IComparer<TNullable<Integer>>;
begin
  A := TNullableComparer<Integer>.DefaultOrdering;
  B := TNullableComparer<Integer>.DefaultOrdering;
  Assert.IsTrue(Pointer(A) = Pointer(B), 'DefaultOrdering must return the same cached instance for the same T');
end;

procedure TNullableComparerSetTests.DifferentTHaveDistinctSingletons;
var
  LStr: IEqualityComparer<TNullable<string>>;
  LInt: IEqualityComparer<TNullable<Integer>>;
begin
  { Each closed T has its own class-var pair, so their comparers are distinct
    objects. Comparing the raw pointers is enough to prove they are not shared. }
  LStr := TNullableComparer<string>.DefaultEquality;
  LInt := TNullableComparer<Integer>.DefaultEquality;
  Assert.IsTrue(Pointer(LStr) <> Pointer(LInt), 'distinct T must not share a comparer instance');
end;

procedure TNullableComparerSetTests.NamedAccessorReturnsSharedEqualityComparer;
var
  LNamed, LGeneric: IEqualityComparer<TNullableString>;
begin
  { TNullableString = TNullable<string>, so the named accessor and the generic
    DefaultEquality are the same interface type and must hand out the same
    cached instance. }
  LNamed := NullableStringComparer;
  LGeneric := TNullableComparer<string>.DefaultEquality;
  Assert.IsTrue(Pointer(LNamed) = Pointer(LGeneric), 'the named accessor must forward to the shared DefaultEquality singleton');
end;

procedure TNullableComparerSetTests.NamedComparerCollidesEqualStringKeys;
var
  D: TDictionary<TNullableString, Integer>;
begin
  { The stock byte-wise record comparer would get managed-string equality wrong;
    NullableStringComparer routes through the record's own Equals/GetHashCode (I-8). }
  D := TDictionary<TNullableString, Integer>.Create(NullableStringComparer);
  try
    D.Add(TNullableString.Create('alpha'), 1);
    D.Add(TNullableString.Null, 2);

    Assert.IsTrue(D.ContainsKey(TNullableString.Create('alpha')), 'equal string keys must collide');
    Assert.AreEqual(1, D[TNullableString.Create('alpha')]);

    Assert.IsTrue(D.ContainsKey(TNullableString.Null), 'a null key must be found');
    Assert.AreEqual(2, D[TNullableString.Null]);

    Assert.IsFalse(D.ContainsKey(TNullableString.Create('beta')));
  finally
    D.Free;
  end;
end;

procedure TNullableComparerSetTests.DefaultEqualityHonoursNullEquality;
var
  C: IEqualityComparer<TNullable<Integer>>;
begin
  C := TNullableComparer<Integer>.DefaultEquality;
  Assert.IsTrue(C.Equals(TNullable<Integer>.Null, TNullable<Integer>.Null), 'two nulls are equal (I-5)');
  Assert.IsFalse(C.Equals(TNullable<Integer>.Null, TNullable<Integer>.Create(5)));
  Assert.IsTrue(C.Equals(TNullable<Integer>.Create(5), TNullable<Integer>.Create(5)));
  Assert.AreEqual(NativeInt(0), NativeInt(C.GetHashCode(TNullable<Integer>.Null)), 'null hashes to 0');
end;

procedure TNullableComparerSetTests.DefaultOrderingSortsNullBelowValue;
var
  L: TList<TNullableInteger>;
begin
  L := TList<TNullableInteger>.Create(TNullableComparer<Integer>.DefaultOrdering);
  try
    L.Add(TNullableInteger.Create(10));
    L.Add(TNullableInteger.Null);
    L.Add(TNullableInteger.Create(5));
    L.Sort;

    Assert.IsTrue(L[0].IsNull, 'null must sort below every value (I-5)');
    Assert.AreEqual(5, L[1].Value);
    Assert.AreEqual(10, L[2].Value);
  finally
    L.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TNullableComparerSetTests);

end.
