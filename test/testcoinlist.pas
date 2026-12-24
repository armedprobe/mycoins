unit TestCoinList;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, CoreTypes, CoreCoinList;

type
  TTestCoinList = class(TTestCase)
  private
    function Coin(const AID, ASymbol: string; const AMarketCap: Int64): TCoinRef;
    function Picked(const ALoaded, AUsed: TCoinRefs): TCoinRefs;
    function FindCoin(const ACoins: TCoinRefs; const AID: string): TCoinRef;
  published
    procedure TestKeepsHigherCapOnTicker;
    procedure TestHigherCapWinsRegardlessOfOrder;
    procedure TestBelowThresholdSkipped;
    procedure TestUsedCoinKeepsTicker;
    procedure TestUsedCoinBeatsLoadedWithSameTicker;
    procedure TestUsedCoinTakesLoadedTicker;
    procedure TestStoredTickerOfAnotherUsedCoinWins;
    procedure TestTwoUsedCoinsSameCatalogTickerHigherCapWins;
    procedure TestFreedTickerAvailableNextUpdate;
    procedure TestEmptyTickerSkipped;
    procedure TestDuplicateIdPickedOnce;
    procedure TestTickerNormalizedToLowerCase;
  end;

implementation

const
  CapHigh: Int64 = 1000000000000;
  CapMid: Int64 = 5000000000;
  CapLow: Int64 = 100000000;
  MsgNotFound: string = 'Монета не найдена в отборе: ';

function TTestCoinList.Coin(const AID, ASymbol: string;
  const AMarketCap: Int64): TCoinRef;
begin
  Result.ID := AID;
  Result.Symbol := ASymbol;
  Result.Name := AID;
  Result.IconURL := '';
  Result.MarketCap := AMarketCap;
end;

function TTestCoinList.Picked(const ALoaded, AUsed: TCoinRefs): TCoinRefs;
begin
  Result := PickCatalogCoins(ALoaded, AUsed);
end;

function TTestCoinList.FindCoin(const ACoins: TCoinRefs; const AID: string): TCoinRef;
var
  I: Integer;
begin
  for I := 0 to High(ACoins) do
    if ACoins[I].ID = AID then
      Exit(ACoins[I]);
  Fail(MsgNotFound + AID);
  Result := Default(TCoinRef);
end;

procedure TTestCoinList.TestKeepsHigherCapOnTicker;
var
  Loaded, Res: TCoinRefs;
begin
  SetLength(Loaded, 3);
  Loaded[0] := Coin('bitcoin', 'btc', CapHigh);
  Loaded[1] := Coin('dai', 'dai', CapMid);
  Loaded[2] := Coin('dai-on-pulsechain', 'dai', CapLow);
  Res := Picked(Loaded, nil);
  AssertEquals('две монеты', 2, Length(Res));
  AssertEquals('первая монета', 'bitcoin', Res[0].ID);
  AssertEquals('монета с большей капитализацией', 'dai', Res[1].ID);
end;

procedure TTestCoinList.TestHigherCapWinsRegardlessOfOrder;
var
  Loaded, Res: TCoinRefs;
begin
  SetLength(Loaded, 2);
  Loaded[0] := Coin('low-dai', 'dai', CapLow);
  Loaded[1] := Coin('high-dai', 'dai', CapMid);
  Res := Picked(Loaded, nil);
  AssertEquals('одна монета', 1, Length(Res));
  AssertEquals('осталась с наибольшей капитализацией', 'high-dai', Res[0].ID);
  AssertEquals('тикер', 'dai', Res[0].Symbol);
end;

procedure TTestCoinList.TestBelowThresholdSkipped;
var
  Loaded, Res: TCoinRefs;
begin
  SetLength(Loaded, 4);
  Loaded[0] := Coin('below', 'low', 19999999);
  Loaded[1] := Coin('exact', 'exact', 20000000);
  Loaded[2] := Coin('no-cap', 'nocap', 0);
  Loaded[3] := Coin('high', 'high', 40000000);
  Res := Picked(Loaded, nil);
  AssertEquals('ниже порога и без капитализации пропущены', 2, Length(Res));
  AssertEquals('ровно порог загружен', 'exact', Res[0].ID);
  AssertEquals('выше порога загружен', 'high', Res[1].ID);
end;

procedure TTestCoinList.TestUsedCoinKeepsTicker;
var
  Loaded, Used, Res: TCoinRefs;
begin
  SetLength(Loaded, 2);
  Loaded[0] := Coin('new-dai', 'dai', CapLow);
  Loaded[1] := Coin('bitcoin', 'btc', CapLow);
  SetLength(Used, 1);
  Used[0] := Coin('old-dai', 'dai', 0);
  Res := Picked(Loaded, Used);
  AssertEquals('две монеты: bitcoin и монета из сделок', 2, Length(Res));
  AssertEquals('новая с тикером dai пропущена', 'bitcoin', Res[0].ID);
  AssertEquals('монета из сделок сохранила тикер dai', 'dai',
    FindCoin(Res, 'old-dai').Symbol);
end;

procedure TTestCoinList.TestUsedCoinBeatsLoadedWithSameTicker;
var
  Loaded, Used, Res: TCoinRefs;
begin
  SetLength(Loaded, 2);
  Loaded[0] := Coin('other', 'xyz', CapHigh);
  Loaded[1] := Coin('used', 'xyz', CapLow);
  SetLength(Used, 1);
  Used[0] := Coin('used', 'xyz', 0);
  Res := Picked(Loaded, Used);
  AssertEquals('одна монета', 1, Length(Res));
  AssertEquals('монета из сделок', 'used', Res[0].ID);
end;

procedure TTestCoinList.TestUsedCoinTakesLoadedTicker;
var
  Loaded, Used, Res: TCoinRefs;
begin
  SetLength(Loaded, 2);
  Loaded[0] := Coin('a', 'new', CapLow);
  Loaded[1] := Coin('b', 'renamed', CapLow);
  SetLength(Used, 1);
  Used[0] := Coin('b', 'old', 0);
  Res := Picked(Loaded, Used);
  AssertEquals('обе монеты', 2, Length(Res));
  AssertEquals('новый тикер свободен', 'new', Res[0].Symbol);
  AssertEquals('тикер монеты из сделок — из загруженного списка', 'renamed',
    Res[1].Symbol);
end;

procedure TTestCoinList.TestStoredTickerOfAnotherUsedCoinWins;
var
  Loaded, Used, Res: TCoinRefs;
begin
  SetLength(Loaded, 1);
  Loaded[0] := Coin('new-abc', 'abc', CapHigh);
  SetLength(Used, 1);
  Used[0] := Coin('old-abc', 'abc', 0);
  Res := Picked(Loaded, Used);
  AssertEquals('конфликт не блокирует отбор', 1, Length(Res));
  AssertEquals('монета из сделок сохранила свой тикер', 'old-abc', Res[0].ID);
  AssertEquals('тикер из справочника', 'abc', Res[0].Symbol);
end;

procedure TTestCoinList.TestTwoUsedCoinsSameCatalogTickerHigherCapWins;
var
  Loaded, Used, Res: TCoinRefs;
begin
  SetLength(Loaded, 2);
  Loaded[0] := Coin('used-1', 'same', CapLow);
  Loaded[1] := Coin('used-2', 'same', CapMid);
  SetLength(Used, 2);
  Used[0] := Coin('used-1', 'old1', 0);
  Used[1] := Coin('used-2', 'old2', 0);
  Res := Picked(Loaded, Used);
  AssertEquals('обе монеты из сделок сохранены', 2, Length(Res));
  AssertEquals('монета с меньшей капитализацией сохранила свой тикер', 'old1',
    FindCoin(Res, 'used-1').Symbol);
  AssertEquals('тикер каталога получила монета с большей капитализацией', 'same',
    FindCoin(Res, 'used-2').Symbol);
end;

procedure TTestCoinList.TestFreedTickerAvailableNextUpdate;
var
  Loaded, Used, Res, UsedNext, ResNext: TCoinRefs;
begin
  SetLength(Loaded, 2);
  Loaded[0] := Coin('a', 'new', CapLow);
  Loaded[1] := Coin('b', 'old', CapMid);
  SetLength(Used, 2);
  Used[0] := Coin('a', 'old', 0);
  Used[1] := Coin('b', 'bbb', 0);

  Res := Picked(Loaded, Used);
  AssertEquals('первое обновление: a получает тикер каталога', 'new',
    FindCoin(Res, 'a').Symbol);
  AssertEquals('первое обновление: b сохраняет тикер из справочника', 'bbb',
    FindCoin(Res, 'b').Symbol);

  SetLength(UsedNext, 2);
  UsedNext[0] := Coin('a', 'new', 0);
  UsedNext[1] := Coin('b', 'bbb', 0);
  ResNext := Picked(Loaded, UsedNext);
  AssertEquals('второе обновление: тикер a не меняется', 'new',
    FindCoin(ResNext, 'a').Symbol);
  AssertEquals('второе обновление: b получает освобождённый тикер', 'old',
    FindCoin(ResNext, 'b').Symbol);
end;

procedure TTestCoinList.TestEmptyTickerSkipped;
var
  Loaded, Res: TCoinRefs;
begin
  SetLength(Loaded, 2);
  Loaded[0] := Coin('nosymbol', '', CapHigh);
  Loaded[1] := Coin('bitcoin', 'BTC', CapHigh);
  Res := Picked(Loaded, nil);
  AssertEquals('монета без тикера пропущена', 1, Length(Res));
  AssertEquals('остался bitcoin', 'bitcoin', Res[0].ID);
end;

procedure TTestCoinList.TestDuplicateIdPickedOnce;
var
  Loaded, Res: TCoinRefs;
begin
  SetLength(Loaded, 2);
  Loaded[0] := Coin('bitcoin', 'btc', CapHigh);
  Loaded[1] := Coin('bitcoin', 'btc', CapHigh);
  Res := Picked(Loaded, nil);
  AssertEquals('одна запись на id', 1, Length(Res));
end;

procedure TTestCoinList.TestTickerNormalizedToLowerCase;
var
  Loaded, Res: TCoinRefs;
begin
  SetLength(Loaded, 1);
  Loaded[0] := Coin('bitcoin', 'BTC', CapHigh);
  Res := Picked(Loaded, nil);
  AssertEquals('тикер в нижнем регистре', 'btc', Res[0].Symbol);
end;

initialization
  RegisterTest(TTestCoinList);
end.
