unit TestCoinGecko;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, CoreTypes, InfraCoinGecko;

type
  TTestCoinGecko = class(TTestCase)
  published
    procedure TestMissingMarketCapSkippedWithoutStop;
    procedure TestBelowThresholdStops;
    procedure TestHighCapsAllLoaded;
    procedure TestEmptyArrayError;
    procedure TestAllWithoutMarketCapIsLoadError;
    procedure TestValidateLoadedCoinsNeedsTickerAndCap;
  end;

implementation

const
  PageWithNull: string = '[{"id":"alpha","symbol":"AAA","name":"Alpha","image":"http://a","market_cap":100000000},{"id":"nocap","symbol":"NOC","name":"No Cap","image":"","market_cap":null},{"id":"gamma","symbol":"CCC","name":"Gamma","image":"","market_cap":40000000}]';
  PageWithLow: string = '[{"id":"alpha","symbol":"AAA","name":"Alpha","image":"http://a","market_cap":100000000},{"id":"beta","symbol":"BBB","name":"Beta","image":"","market_cap":10000000},{"id":"gamma","symbol":"CCC","name":"Gamma","image":"","market_cap":40000000}]';
  PageAllHigh: string = '[{"id":"alpha","symbol":"AAA","name":"Alpha","image":"http://a","market_cap":100000000},{"id":"gamma","symbol":"CCC","name":"Gamma","image":"","market_cap":40000000}]';
  PageAllNull: string = '[{"id":"alpha","symbol":"AAA","name":"Alpha","image":"","market_cap":null},{"id":"beta","symbol":"BBB","name":"Beta","image":"","market_cap":0}]';

procedure TTestCoinGecko.TestMissingMarketCapSkippedWithoutStop;
var
  Coins: TCoinRefs;
  Err: string;
  PageCount, I: Integer;
  Stop, Ok: Boolean;
begin
  Coins := nil;
  Ok := ParseMarketsPage(PageWithNull, 20000000, Coins, PageCount, Stop, Err);
  AssertTrue('страница разобрана', Ok);
  AssertEquals('число записей страницы', 3, PageCount);
  AssertFalse('монета без капитализации не останавливает загрузку', Stop);
  AssertEquals('монета без капитализации пропущена', 2, Length(Coins));
  AssertEquals('первая монета', 'alpha', Coins[0].ID);
  AssertEquals('тикер в нижнем регистре', 'aaa', Coins[0].Symbol);
  AssertEquals('капитализация первой', Int64(100000000), Coins[0].MarketCap);
  AssertEquals('вторая монета', 'gamma', Coins[1].ID);
  for I := 0 to High(Coins) do
    AssertTrue('монет без капитализации нет', Coins[I].MarketCap > 0);
end;

procedure TTestCoinGecko.TestBelowThresholdStops;
var
  Coins: TCoinRefs;
  Err: string;
  PageCount: Integer;
  Stop, Ok: Boolean;
begin
  Coins := nil;
  Ok := ParseMarketsPage(PageWithLow, 20000000, Coins, PageCount, Stop, Err);
  AssertTrue('страница разобрана', Ok);
  AssertEquals('число записей страницы', 3, PageCount);
  AssertTrue('монета ниже порога останавливает загрузку', Stop);
  AssertEquals('после порога монеты не загружаются', 1, Length(Coins));
  AssertEquals('загружена только первая', 'alpha', Coins[0].ID);
end;

procedure TTestCoinGecko.TestHighCapsAllLoaded;
var
  Coins: TCoinRefs;
  Err: string;
  PageCount: Integer;
  Stop, Ok: Boolean;
begin
  Coins := nil;
  Ok := ParseMarketsPage(PageAllHigh, 20000000, Coins, PageCount, Stop, Err);
  AssertTrue('страница разобрана', Ok);
  AssertEquals('число записей страницы', 2, PageCount);
  AssertFalse('остановки нет', Stop);
  AssertEquals('обе монеты загружены', 2, Length(Coins));
end;

procedure TTestCoinGecko.TestEmptyArrayError;
var
  Coins: TCoinRefs;
  Err: string;
  PageCount: Integer;
  Stop, Ok: Boolean;
begin
  Coins := nil;
  Ok := ParseMarketsPage('[]', 20000000, Coins, PageCount, Stop, Err);
  AssertFalse('пустой ответ — ошибка', Ok);
  AssertTrue('есть текст ошибки', Err <> '');
end;

procedure TTestCoinGecko.TestAllWithoutMarketCapIsLoadError;
var
  Coins: TCoinRefs;
  Err: string;
  PageCount: Integer;
  Stop, Ok: Boolean;
begin
  Coins := nil;
  Ok := ParseMarketsPage(PageAllNull, 20000000, Coins, PageCount, Stop, Err);
  AssertTrue('страница разобрана', Ok);
  AssertEquals('все монеты без капитализации пропущены', 0, Length(Coins));
  AssertFalse('пустой результат загрузки — ошибка',
    ValidateLoadedCoins(Coins, 20000000, Err));
  AssertTrue('есть текст ошибки', Err <> '');
end;

procedure TTestCoinGecko.TestValidateLoadedCoinsNeedsTickerAndCap;
var
  Coins: TCoinRefs;
  Err: string;
begin
  SetLength(Coins, 1);
  Coins[0].ID := 'no-symbol';
  Coins[0].Symbol := '';
  Coins[0].MarketCap := 100000000;
  AssertFalse('монета без тикера не считается',
    ValidateLoadedCoins(Coins, 20000000, Err));

  Coins[0].Symbol := 'btc';
  Coins[0].MarketCap := 10000000;
  AssertFalse('монета ниже порога не считается',
    ValidateLoadedCoins(Coins, 20000000, Err));

  Coins[0].MarketCap := 20000000;
  AssertTrue('монета с тикером и капитализацией на пороге подходит',
    ValidateLoadedCoins(Coins, 20000000, Err));
  AssertEquals('ошибки нет', '', Err);
end;

initialization
  RegisterTest(TTestCoinGecko);
end.
