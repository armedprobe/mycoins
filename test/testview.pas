unit TestView;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, CoreTypes, CoreView;

type
  TTestView = class(TTestCase)
  published
    procedure TestInitialIsAssets;
    procedure TestOpenCoinAndBack;
    procedure TestBackFromAssetsNoChange;
    procedure TestReconcileKeepsCoinDeals;
    procedure TestReconcileMissingCoinReturnsAssets;
    procedure TestHiddenBySmallBalanceCountsAsMissing;
    procedure TestPrefillSourceInAssets;
    procedure TestPrefillSourceInDeals;
    procedure TestPrefillWithoutFocusEmpty;
  end;

implementation

procedure TTestView.TestInitialIsAssets;
var
  V: TMainView;
begin
  V := TMainView.Create;
  try
    AssertEquals('начальный вид — список активов', Ord(vmAssets), Ord(V.Mode));
    AssertEquals('монета не открыта', '', V.CoinID);
  finally
    V.Free;
  end;
end;

procedure TTestView.TestOpenCoinAndBack;
var
  V: TMainView;
begin
  V := TMainView.Create;
  try
    V.OpenCoin('bitcoin');
    AssertEquals('открыты сделки монеты', Ord(vmCoinDeals), Ord(V.Mode));
    AssertEquals('открытая монета', 'bitcoin', V.CoinID);
    V.BackToList;
    AssertEquals('возврат к списку активов', Ord(vmAssets), Ord(V.Mode));
    AssertEquals('монета закрыта', '', V.CoinID);
  finally
    V.Free;
  end;
end;

procedure TTestView.TestBackFromAssetsNoChange;
var
  V: TMainView;
begin
  V := TMainView.Create;
  try
    V.BackToList;
    AssertEquals('возврат из списка ничего не меняет', Ord(vmAssets), Ord(V.Mode));
    AssertEquals('монета не открыта', '', V.CoinID);
  finally
    V.Free;
  end;
end;

procedure TTestView.TestReconcileKeepsCoinDeals;
var
  V: TMainView;
  Assets: TPositionRows;
  Reason: string;
begin
  SetLength(Assets, 1);
  Assets[0] := Default(TPositionRow);
  Assets[0].CoinID := 'bitcoin';
  V := TMainView.Create;
  try
    V.OpenCoin('bitcoin');
    V.Reconcile(Assets, Reason);
    AssertEquals('сделки монеты сохранены', Ord(vmCoinDeals), Ord(V.Mode));
    AssertEquals('монета осталась открытой', 'bitcoin', V.CoinID);
    AssertEquals('причина не нужна', '', Reason);
  finally
    V.Free;
  end;
end;

procedure TTestView.TestReconcileMissingCoinReturnsAssets;
var
  V: TMainView;
  Assets: TPositionRows;
  Reason: string;
begin
  SetLength(Assets, 1);
  Assets[0] := Default(TPositionRow);
  Assets[0].CoinID := 'ethereum';
  V := TMainView.Create;
  try
    V.OpenCoin('bitcoin');
    V.Reconcile(Assets, Reason);
    AssertEquals('возврат к списку активов', Ord(vmAssets), Ord(V.Mode));
    AssertEquals('монета закрыта', '', V.CoinID);
    AssertTrue('причина задана', Reason <> '');
    AssertTrue('причина называет монету', Pos('bitcoin', Reason) > 0);
  finally
    V.Free;
  end;
end;

procedure TTestView.TestHiddenBySmallBalanceCountsAsMissing;
var
  V: TMainView;
  Assets: TPositionRows;
  Reason: string;
begin
  { Форма передаёт уже отфильтрованный список: скрытая малым остатком монета
    отсутствует в нём так же, как удалённая. }
  SetLength(Assets, 1);
  Assets[0] := Default(TPositionRow);
  Assets[0].CoinID := 'ethereum';
  V := TMainView.Create;
  try
    V.OpenCoin('bitcoin');
    V.Reconcile(Assets, Reason);
    AssertEquals('скрытая монета считается пропавшей', Ord(vmAssets),
      Ord(V.Mode));
    AssertEquals('монета закрыта', '', V.CoinID);
    AssertTrue('причина называет монету', Pos('bitcoin', Reason) > 0);
  finally
    V.Free;
  end;
end;

procedure TTestView.TestPrefillSourceInAssets;
var
  V: TMainView;
begin
  V := TMainView.Create;
  try
    AssertEquals('в списке — фокусная монета', 'bitcoin',
      V.PrefillCoin('bitcoin'));
  finally
    V.Free;
  end;
end;

procedure TTestView.TestPrefillSourceInDeals;
var
  V: TMainView;
begin
  V := TMainView.Create;
  try
    V.OpenCoin('bitcoin');
    AssertEquals('в сделках — открытая монета', 'bitcoin',
      V.PrefillCoin('ethereum'));
  finally
    V.Free;
  end;
end;

procedure TTestView.TestPrefillWithoutFocusEmpty;
var
  V: TMainView;
begin
  V := TMainView.Create;
  try
    AssertEquals('без фокуса — пусто', '', V.PrefillCoin(''));
  finally
    V.Free;
  end;
end;

initialization
  RegisterTest(TTestView);
end.
