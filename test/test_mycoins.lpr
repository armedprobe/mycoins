program test_mycoins;

{$mode objfpc}{$H+}{$codepage utf8}

uses
  Classes, consoletestrunner, TestCalc, TestCoinList, TestCoinGecko, TestStore,
  TestCsvImport, TestView, TestAppDb, TestDbFiles, TestQuoteRefresh;

var
  App: TTestRunner;

begin
  DefaultSystemCodePage := CP_UTF8;
  Randomize;
  App := TTestRunner.Create(nil);
  try
    App.Initialize;
    App.Title := 'mycoins core tests';
    App.Run;
  finally
    App.Free;
  end;
end.
