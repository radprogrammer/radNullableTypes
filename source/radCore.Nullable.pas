unit radCore.Nullable;

interface

uses
  Classes,
  SysUtils;

type

  TNullValue = record
  end;

  ENullableException = class(Exception);
  ENullablePointerAssignment = class(ENullableException);

  TNullable<T> = record
  private
    FHasValue:Boolean;
    FValue:T;
    function GetValue:T;
    procedure SetValue(AValue:T);
  public
    procedure Clear;

    property HasValue:Boolean read FHasValue;
    property Value:T read GetValue write SetValue;

    class operator Initialize(out Dest:TNullable<T>);

    class operator Implicit(AValue:T):TNullable<T>;
    class operator Implicit(const AValue:TNullable<T>):T;
    class operator Implicit(const AValue:TNullValue):TNullable<T>;
    class operator Implicit(AValue:Pointer):TNullable<T>;

    class operator Explicit(const AValue:T):TNullable<T>;

    class operator Equal(const A:TNullable<T>; const B:TNullable<T>):Boolean;
    class operator NotEqual(const A:TNullable<T>; const B:TNullable<T>):Boolean;

    class operator Equal(const A:TNullable<T>; const B:TNullValue):Boolean;
    class operator NotEqual(const A:TNullable<T>; const B:TNullValue):Boolean;
  end;


var
  NullValue:TNullValue;
  NullString:TNullable<string>;
  NullBoolean:TNullable<Boolean>;
  NullInteger:TNullable<Integer>;
  NullInt64:TNullable<Int64>;
  NullDouble:TNullable<Double>;
  NullDateTime:TNullable<TDateTime>;


implementation
uses
  System.Generics.Defaults;


class operator TNullable<T>.Initialize(out Dest:TNullable<T>);
begin
  Dest.FHasValue := False;
end;


function TNullable<T>.GetValue:T;
begin
  if FHasValue then
  begin
    Result := FValue;
  end
  else
  begin
    Result := Default(T); // exception instead?
  end;
end;


procedure TNullable<T>.SetValue(AValue:T);
begin
  FValue := AValue;
  FHasValue := True;
end;


procedure TNullable<T>.Clear;
begin
  Value := Default(T);
  FHasValue := False;
end;


class operator TNullable<T>.Implicit(AValue:T):TNullable<T>;
begin
  Result.Value := AValue;
  //Result.FHasValue := True; // redundant, just set true by SetValue
end;


class operator TNullable<T>.Implicit(const AValue:TNullable<T>):T;
begin
  if AValue.HasValue then
  begin
    Result := AValue.Value;
  end
  else
  begin
    Result := Default(T);
  end;
end;


class operator TNullable<T>.Implicit(const AValue:TNullValue):TNullable<T>;
begin
  Result.Value := Default(T);
  Result.FHasValue := False;
end;


class operator TNullable<T>.Implicit(AValue:Pointer):TNullable<T>;
begin
  if AValue = nil then
  begin
    Result.Clear;
  end
  else
  begin
    raise ENullablePointerAssignment.Create('TNullable invalid pointer typecast');
  end;
end;


class operator TNullable<T>.Explicit(const AValue:T):TNullable<T>;
begin
  Result.Value := AValue;
  Result.FHasValue := True;
end;


class operator TNullable<T>.Equal(const A:TNullable<T>; const B:TNullable<T>):Boolean;
begin
  if A.HasValue = B.HasValue then
  begin
    Result := TEqualityComparer<T>.Default.Equals(A.Value, B.Value)
  end
  else
  begin
    Result := False;
  end;
end;

class operator TNullable<T>.NotEqual(const A:TNullable<T>; const B:TNullable<T>):Boolean;
begin
  if A.HasValue = B.HasValue then
  begin
    Result := not TEqualityComparer<T>.Default.Equals(A.Value, B.Value)
  end
  else
  begin
    Result := True;
  end;
end;

class operator TNullable<T>.Equal(const A:TNullable<T>; const B:TNullValue):Boolean;
begin
  Result := not A.HasValue;
end;


class operator TNullable<T>.NotEqual(const A:TNullable<T>; const B:TNullValue):Boolean;
begin
  Result := A.HasValue;
end;


end.
