unit Test.radNullable.Smoke;

interface

uses
  DUnitX.TestFramework;

type

  [TestFixture]
  TDUnitXToolingValidation = class
  public

    ///<summary> Smoke test just to ensure the basic tooling is operational </summary>
    [Test] procedure ShouldReportSuccess;

    ///<summary>Precommit hook expects /source/radNullable.Info.pas to have a version</summary>
    [Test] procedure EnsureVersionDefined;
  end;


implementation
uses
  radNullable.Info;


procedure TDUnitXToolingValidation.ShouldReportSuccess;
begin
  Assert.IsTrue(True, 'Smoketest - should be true');
end;


procedure TDUnitXToolingValidation.EnsureVersionDefined;
begin
  Assert.IsNotEmpty(radNullable.Info.Version);
end;

initialization
  TDUnitX.RegisterTestFixture(TDUnitXToolingValidation);

end.
