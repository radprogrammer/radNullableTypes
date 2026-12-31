program NullableDemo;

{$APPTYPE CONSOLE}

{
  radNullableTypes -- a short console tour.

    Part 1  TNullable<T> basics (two-state: null / value).
    Part 2  TTriState<T> as a JSON Merge Patch payload -- the headline, showing
            omit / null / value on the wire.
}

uses
  System.SysUtils,
  System.TypInfo,
  System.JSON,
  radNullable in '..\..\source\radNullable.pas',
  radNullable.Rtti in '..\..\source\radNullable.Rtti.pas';

procedure ShowNullableBasics;
var
  Age: TNullable<Integer>;
begin
  Writeln('== TNullable<Integer> basics ==');
  Writeln('  fresh local IsNull      : ', BoolToStr(Age.IsNull, True));   // True

  Age := 42;                                                              // implicit lift
  Writeln('  after := 42 -> HasValue : ', BoolToStr(Age.HasValue, True), ', Value = ', Age.Value);

  Age := NullValue;                                                       // the null sentinel
  Writeln('  after := NullValue      : ValueOrDefault(-1) = ', Age.ValueOrDefault(-1));  // -1

  Age := 7;
  Writeln('  mixed compare (7 = Age) : ', BoolToStr(7 = Age, True));      // True
  Writeln('  explicit Integer(Age)   : ', Integer(Age));                  // 7  (explicit unwrap)
  Writeln;
end;

function DescribeState(const AField: TTriState<string>): string;
begin
  if AField.IsUnset then
    Result := 'Unset  -> (property omitted)'
  else if AField.IsNull then
    Result := 'Null   -> "field": null'
  else
    Result := 'Value  -> "field": "' + AField.Value + '"';
end;

procedure AddTriState(AObj: TJSONObject; const AName: string; ATypeInfo: PTypeInfo; AInstance: Pointer);
var
  LJson: TJSONValue;
begin
  { The serializer-less path: TriStateToJSON returns False for Unset (so we omit
    the property) and otherwise hands back the value to emit -- TJSONNull for Null,
    the encoded value for Value. AddPair takes ownership of LJson. }
  if TNullableRtti.TriStateToJSON(ATypeInfo, AInstance, LJson) then
    AObj.AddPair(AName, LJson);
end;

procedure ShowMergePatch;
var
  Name, Email, Phone: TTriState<string>;
  Patch: TJSONObject;
begin
  Writeln('== TTriState<string> as a JSON Merge Patch ==');

  // Name: leave untouched -> stays Unset (the default).
  Email := 'a@b.c';   // set a new value
  Phone := NullValue; // explicitly clear

  // Demonstrate tri-state
  Writeln('  Name  : ', DescribeState(Name));         // Unset
  Writeln('  Email : ', DescribeState(Email));        // Value
  Writeln('  Phone : ', DescribeState(Phone));        // Null

  Patch := TJSONObject.Create;
  try
    AddTriState(Patch, 'name',  TypeInfo(TTriState<string>), @Name);
    AddTriState(Patch, 'email', TypeInfo(TTriState<string>), @Email);
    AddTriState(Patch, 'phone', TypeInfo(TTriState<string>), @Phone);
    Writeln;
    Writeln('  emitted PATCH body: ', Patch.ToJSON);   // Note that "name" is missing: { "email" : "a@b.c", "phone" : null }
  finally
    Patch.Free;
  end;
  Writeln;
end;

begin
  try
    Writeln('radNullableTypes demo');
    Writeln('---------------------');
    Writeln;
    ShowNullableBasics;
    ShowMergePatch;
    Writeln('Done.');

    {$WARN SYMBOL_PLATFORM OFF}
    if DebugHook <> 0 then
    {$WARN SYMBOL_PLATFORM ON}
      Readln;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      { Non-zero, so the release gate's RUN step can actually fail. Printing the message
        and exiting 0 made this handler indistinguishable from a clean tour for anything
        reading the process status -- the same defect #43 fixed in the test runner -- which
        would have made "the demo runs as part of the gate" (#35) a check that cannot fail.
        1 rather than a distinct code: there is nothing here to tell apart. }
      ExitCode := 1;
    end;
  end;
end.
