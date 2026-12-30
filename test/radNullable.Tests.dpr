program radNullable.Tests;

//--- Begin ConsoleProject template changes
(*
  The "CI" define should be passed to msbuild when building outside the IDE
  /p:DCC_Define="$(DCC_Define);CI"

  This ensures TestInsight runner is not activated in headless environments but
  is maintained for manually running in the IDE without having to add and
  maintain a dedicated Build Config just for CI usage - or externally patching
  the .proj when running CI
*)

{$IFDEF CI}
  {$UNDEF TESTINSIGHT}
{$ENDIF}
//--- End ConsoleProject template changes

{$IFNDEF TESTINSIGHT}
{$APPTYPE CONSOLE}
{$ENDIF}
{$STRONGLINKTYPES ON}
uses
  System.SysUtils,
  {$IFDEF TESTINSIGHT}
  TestInsight.DUnitX,
  {$ENDIF }
  DUnitX.Loggers.Xml.NUnit,
  {$IFNDEF TESTINSIGHT}
  DUnitX.Loggers.Console,
  {$ENDIF }
  DUnitX.TestFramework,
  Test.radNullable.Smoke in 'Test.radNullable.Smoke.pas',
  Test.radNullable.Core in 'Test.radNullable.Core.pas',
  Test.radNullable.Comparers in 'Test.radNullable.Comparers.pas',
  Test.radNullable.Aliases in 'Test.radNullable.Aliases.pas',
  Test.radNullable.Rtti in 'Test.radNullable.Rtti.pas',
  Test.radNullable.TriState in 'Test.radNullable.TriState.pas',
  Test.radNullable.TriStateRtti in 'Test.radNullable.TriStateRtti.pas',
  radNullable in '..\source\radNullable.pas',
  radNullable.Rtti in '..\source\radNullable.Rtti.pas',
  radNullable.Info in '..\source\radNullable.Info.pas';

{ keep comment here to protect the following conditional from being removed by the IDE when adding a unit }
{$IFNDEF TESTINSIGHT}
const
  { Issue #43. DUnitX defines EXIT_OK = 0, EXIT_ERRORS = 1 and EXIT_OPTIONS_ERROR = 100,
    and nothing else -- so a failure in the try block below used to print its message and
    fall through to exit 0, which is byte-identical to a clean pass. Zero tests would have
    run. 101 sits beside DUnitX's own 100 to say "the runner itself did not get as far as
    running tests", kept distinct from 1 so "the runner broke" is never mistaken for
    "tests failed".

    NOT load-bearing for this repo's pipeline: the delphici TEST action takes its verdict
    from the parsed results rather than the exit code and already catches this (#36). This
    is for anyone invoking the executable directly -- by hand, or from a script that reads
    the process status. }
  EXIT_RUNNER_ERROR = 101;

var
  runner: ITestRunner;
  results: IRunResults;
  logger: ITestLogger;
  nunitLogger : ITestLogger;
{$ENDIF}
begin
{$IFDEF TESTINSIGHT}
  TestInsight.DUnitX.RunRegisteredTests;
{$ELSE}
  try
    //Check command line options, will exit if invalid
    TDUnitX.CheckCommandLine;
    //Create the test runner
    runner := TDUnitX.CreateRunner;
    //Tell the runner to use RTTI to find Fixtures
    runner.UseRTTI := True;
    //When true, Assertions must be made during tests;
    runner.FailsOnNoAsserts := False;

    //tell the runner how we will log things
    //Log to the console window if desired
    if TDUnitX.Options.ConsoleMode <> TDunitXConsoleMode.Off then
    begin
      logger := TDUnitXConsoleLogger.Create(TDUnitX.Options.ConsoleMode = TDunitXConsoleMode.Quiet);
      runner.AddLogger(logger);
    end;
    //Generate an NUnit compatible XML File
    nunitLogger := TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile);
    runner.AddLogger(nunitLogger);

    //Run tests
    results := runner.Execute;
    if not results.AllPassed then
      System.ExitCode := EXIT_ERRORS;

    {$IFNDEF CI}
    //We don't want this happening when running under CI.
    if TDUnitX.Options.ExitBehavior = TDUnitXExitBehavior.Pause then
    begin
      System.Write('Done.. press <Enter> key to quit.');
      System.Readln;
    end;
    {$ENDIF}
  except
    on E: Exception do
    begin
      System.Writeln(E.ClassName, ': ', E.Message);
      { Only when nothing has already claimed the code. TDUnitX.CheckCommandLine sets
        EXIT_OPTIONS_ERROR (100) and THEN raises, so an unconditional assignment here
        would relabel every bad command line as a runner error and lose the distinction
        DUnitX already makes. Measured: without this guard, an unknown option returned
        101 instead of 100. }
      if System.ExitCode = EXIT_OK then
        System.ExitCode := EXIT_RUNNER_ERROR;
    end;
  end;
{$ENDIF}
end.

