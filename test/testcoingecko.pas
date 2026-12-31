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
    procedure TestParseSimplePricesFull;
    procedure TestParseSimplePricesPartialAndNoPrice;
    procedure TestParseSimplePricesEmptyObject;
    procedure TestParseSimplePricesBadFormat;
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

procedure TTestCoinGecko.TestParseSimplePricesFull;
var
  IDs: TQuoteCoinIDs;
  Quotes: TQuotes;
  Err: string;
begin
  SetLength(IDs, 2);
  IDs[0] := 'bitcoin';
  IDs[1] := 'ethereum';
  Quotes := nil;
  AssertTrue('ответ разобран', ParseSimplePrices(
    '{"bitcoin":{"usd":50000.5},"ethereum":{"usd":3000}}',
    IDs, Quotes, Err));
  AssertEquals('ошибки нет', '', Err);
  AssertEquals('две котировки', 2, Length(Quotes));
  AssertEquals('монета bitcoin', 'bitcoin', Quotes[0].CoinID);
  AssertEquals('валюта usd', 'usd', Quotes[0].CurID);
  AssertEquals('цена bitcoin в масштабе 1e8', Int64(5000050000000),
    Quotes[0].Price);
  AssertEquals('монета ethereum', 'ethereum', Quotes[1].CoinID);
  AssertEquals('цена ethereum в масштабе 1e8', Int64(300000000000),
    Quotes[1].Price);
end;

procedure TTestCoinGecko.TestParseSimplePricesPartialAndNoPrice;
var
  IDs: TQuoteCoinIDs;
  Quotes: TQuotes;
  Err: string;
begin
  SetLength(IDs, 3);
  IDs[0] := 'bitcoin';
  IDs[1] := 'ethereum';
  IDs[2] := 'litecoin';
  Quotes := nil;
  AssertTrue('ответ разобран', ParseSimplePrices(
    '{"bitcoin":{"usd":10},"ethereum":{"usd":null},"litecoin":{}}',
    IDs, Quotes, Err));
  AssertEquals('ошибки нет', '', Err);
  AssertEquals('только монета с ценой', 1, Length(Quotes));
  AssertEquals('это bitcoin', 'bitcoin', Quotes[0].CoinID);
  AssertEquals('цена bitcoin', Int64(1000000000), Quotes[0].Price);
end;

procedure TTestCoinGecko.TestParseSimplePricesEmptyObject;
var
  IDs: TQuoteCoinIDs;
  Quotes: TQuotes;
  Err: string;
begin
  SetLength(IDs, 1);
  IDs[0] := 'bitcoin';
  Quotes := nil;
  AssertTrue('пустой объект — корректный ответ без котировок',
    ParseSimplePrices('{}', IDs, Quotes, Err));
  AssertEquals('котировок нет', 0, Length(Quotes));
  AssertEquals('ошибки нет', '', Err);
end;

procedure TTestCoinGecko.TestParseSimplePricesBadFormat;
var
  IDs: TQuoteCoinIDs;
  Quotes: TQuotes;
  Err: string;
begin
  SetLength(IDs, 1);
  IDs[0] := 'bitcoin';

  Quotes := nil;
  Err := '';
  AssertFalse('пустой ответ — ошибка',
    ParseSimplePrices('', IDs, Quotes, Err));
  AssertTrue('есть текст ошибки', Err <> '');

  Quotes := nil;
  Err := '';
  AssertFalse('некорректный JSON — ошибка',
    ParseSimplePrices('not-json', IDs, Quotes, Err));
  AssertTrue('есть текст ошибки', Err <> '');

  Quotes := nil;
  Err := '';
  AssertFalse('массив вместо объекта — ошибка',
    ParseSimplePrices('[]', IDs, Quotes, Err));
  AssertTrue('есть текст ошибки', Err <> '');

  Quotes := nil;
  Err := '';
  AssertFalse('нечисловая цена — ошибка',
    ParseSimplePrices('{"bitcoin":{"usd":"abc"}}', IDs, Quotes, Err));
  AssertTrue('есть текст ошибки', Err <> '');
end;

initialization
  RegisterTest(TTestCoinGecko);
end.
